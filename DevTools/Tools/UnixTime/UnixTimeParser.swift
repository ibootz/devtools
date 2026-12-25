import Foundation

/// 输入格式，对应界面上的三段下拉。
enum UnixInputFormat: Int, CaseIterable, Identifiable {
    case seconds = 0
    case milliseconds = 1
    case iso8601 = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .seconds: return "Unix time (seconds since epoch)"
        case .milliseconds: return "Milliseconds since epoch"
        case .iso8601: return "ISO 8601"
        }
    }
}

struct UnixTimeResult: Equatable {
    var date: Date
    var utc: String
    var local: String
    var unixSeconds: Int64
    var dayOfYear: Int
    var weekOfYear: Int
    var isLeapYear: Bool
    var otherFormats: [String]
}

/// 纯函数：解析、自动识别、相对时间、输出格式化。
enum UnixTimeParser {

    /// 四则算式白名单：只允许数字与 + - * /
    static let expressionPattern = "^[0-9]+([+\\-*/][0-9]+)*$"
    private static let expressionRegex = try! NSRegularExpression(pattern: expressionPattern)
    /// 除数为 0（NSExpression 会静默返回 0，需显式判为非法）
    private static let divisionByZeroRegex = try! NSRegularExpression(pattern: "/0+(?=[+\\-*/]|$)")

    /// 6 个自定义格式（Other formats (local)）
    static let otherFormatStrings = [
        "EEEE, MMM d, yyyy",
        "MM/dd/yyyy",
        "yyyy-MM-dd",
        "MM-dd-yyyy HH:mm",
        "MMM d, h:mm a",
        "MMMM yyyy",
    ]

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let isoWithFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    // MARK: - 输入

    /// 归一化：去掉首尾空白与千分位逗号
    static func normalized(_ input: String) -> String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
    }

    /// 数字或四则算式 → Double
    static func numericValue(_ text: String) -> Double? {
        let range = NSRange(text.startIndex..., in: text)
        if expressionRegex.firstMatch(in: text, range: range) != nil {
            if divisionByZeroRegex.firstMatch(in: text, range: range) != nil { return nil }
            if let value = NSExpression(format: text).expressionValue(with: nil, context: nil) as? NSNumber {
                return value.doubleValue
            }
        }
        return Double(text)
    }

    static func parseISO(_ text: String) -> Date? {
        if let date = isoWithFraction.date(from: text) { return date }
        return isoPlain.date(from: text)
    }

    static func parse(input: String, format: UnixInputFormat) -> Date? {
        let text = normalized(input)
        guard !text.isEmpty else { return nil }
        switch format {
        case .seconds:
            guard let value = numericValue(text), value.isFinite else { return nil }
            return Date(timeIntervalSince1970: value)
        case .milliseconds:
            guard let value = numericValue(text), value.isFinite,
                  value >= Double(Int64.min), value <= Double(Int64.max) else { return nil }
            // 毫秒先按整数除以 1000，丢掉小数部分
            return Date(timeIntervalSince1970: Double(Int64(value) / 1000))
        case .iso8601:
            return parseISO(text)
        }
    }

    /// 自动识别：数字落在 [start, end] → 秒；落在 [start×1000, end×1000] → 毫秒；能按 ISO 8601 解析 → ISO 8601
    static func detectFormat(input: String, start: Double, end: Double) -> UnixInputFormat? {
        let text = normalized(input)
        guard !text.isEmpty else { return nil }
        if let value = numericValue(text), value.isFinite {
            if value >= start && value <= end { return .seconds }
            if value >= start * 1000 && value <= end * 1000 { return .milliseconds }
            return nil
        }
        if parseISO(text) != nil { return .iso8601 }
        return nil
    }

    // MARK: - 相对时间

    /// 手写单位：1 年 = 365 天、1 月 = 30 天；只输出最大的非零单位
    static func relativeString(from date: Date, to now: Date) -> String {
        let delta = now.timeIntervalSince1970 - date.timeIntervalSince1970
        let isPast = delta >= 0
        let d = Int64(abs(delta).rounded(.towardZero))

        let value: Int64
        let unit: String
        if d < 60 {
            value = d; unit = "sec"
        } else if d < 3600 {
            value = d / 60; unit = "min"
        } else if d < 86400 {
            value = d / 3600; unit = "hr"
        } else if d < 2_592_000 {
            value = d / 86400; unit = "d"
        } else if d < 31_536_000 {
            value = d / 2_592_000; unit = "mo"
        } else {
            value = d / 31_536_000; unit = "yr"
        }
        return "\(value) \(unit) \(isPast ? "ago" : "from now")"
    }

    // MARK: - 输出

    static func makeResult(date: Date) -> UnixTimeResult {
        let utcFormatter = ISO8601DateFormatter()
        utcFormatter.timeZone = TimeZone(identifier: "UTC")
        let localFormatter = ISO8601DateFormatter()
        localFormatter.timeZone = .current

        let calendar = Calendar.current
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) ?? 0
        let weekOfYear = calendar.component(.weekOfYear, from: date)
        let year = calendar.component(.year, from: date)
        let isLeapYear = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0

        let others: [String] = otherFormatStrings.map { formatString in
            let formatter = DateFormatter()
            formatter.dateFormat = formatString
            formatter.timeZone = .current
            formatter.locale = .current
            return formatter.string(from: date)
        }

        return UnixTimeResult(
            date: date,
            utc: utcFormatter.string(from: date),
            local: localFormatter.string(from: date),
            unixSeconds: Int64(date.timeIntervalSince1970),
            dayOfYear: dayOfYear,
            weekOfYear: weekOfYear,
            isLeapYear: isLeapYear,
            otherFormats: others
        )
    }

    /// 时区列表每一行的格式
    static func format(date: Date, in timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss EEEE dd MMMM yyyy"
        formatter.timeZone = timeZone
        formatter.locale = .current
        return formatter.string(from: date)
    }
}
