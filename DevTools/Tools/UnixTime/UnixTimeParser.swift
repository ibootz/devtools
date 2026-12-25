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

    /// 系统公历能正确换算的秒数范围（公元前 4713 年至公元 506713 年）；超出后日期会被夹到边界。
    private static let supportedSeconds = -210_866_760_000.0...15_928_153_804_800.0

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
        evaluate(text) ?? Double(text)
    }

    /// 只含数字与 + - * / 的算式求值；格式不符或除数为 0 返回 nil。
    /// 按整数计算（除法向零截断），超出 Int64 后改用浮点。
    private static func evaluate(_ text: String) -> Double? {
        var sum = Operand.integer(0)
        var term: Operand?
        var isSubtracting = false
        var pending = UInt8(ascii: "+")
        var literal: [UInt8] = []

        // 末尾补一个 + 以结算最后一个数字
        for byte in Array(text.utf8) + [UInt8(ascii: "+")] {
            if (0x30...0x39).contains(byte) {
                literal.append(byte)
                continue
            }
            guard "+-*/".utf8.contains(byte), let value = Operand(digits: literal) else { return nil }
            literal.removeAll(keepingCapacity: true)
            switch pending {
            case UInt8(ascii: "*"):
                term = term?.multiplied(by: value)
            case UInt8(ascii: "/"):
                guard let quotient = term?.divided(by: value) else { return nil }
                term = quotient
            default:
                if let term { sum = sum.adding(term, negated: isSubtracting) }
                term = value
                isSubtracting = pending == UInt8(ascii: "-")
            }
            pending = byte
        }
        if let term { sum = sum.adding(term, negated: isSubtracting) }
        return sum.doubleValue
    }

    private enum Operand {
        case integer(Int64)
        case real(Double)

        init?(digits: [UInt8]) {
            let text = String(decoding: digits, as: UTF8.self)
            if let value = Int64(text) {
                self = .integer(value)
            } else if let value = Double(text) {
                self = .real(value)
            } else {
                return nil
            }
        }

        var doubleValue: Double {
            switch self {
            case .integer(let value): return Double(value)
            case .real(let value): return value
            }
        }

        func adding(_ other: Operand, negated: Bool) -> Operand {
            if case .integer(let a) = self, case .integer(let b) = other {
                let (value, overflow) = negated ? a.subtractingReportingOverflow(b) : a.addingReportingOverflow(b)
                if !overflow { return .integer(value) }
            }
            return .real(negated ? doubleValue - other.doubleValue : doubleValue + other.doubleValue)
        }

        func multiplied(by other: Operand) -> Operand {
            if case .integer(let a) = self, case .integer(let b) = other {
                let (value, overflow) = a.multipliedReportingOverflow(by: b)
                if !overflow { return .integer(value) }
            }
            return .real(doubleValue * other.doubleValue)
        }

        func divided(by other: Operand) -> Operand? {
            guard other.doubleValue != 0 else { return nil }
            if case .integer(let a) = self, case .integer(let b) = other { return .integer(a / b) }
            return .real(doubleValue / other.doubleValue)
        }
    }

    static func parseISO(_ text: String) -> Date? {
        guard isExistingDay(text) else { return nil }
        if let date = isoWithFraction.date(from: text) { return date }
        return isoPlain.date(from: text)
    }

    /// ISO8601DateFormatter 会把 2 月 30 日顺延成 3 月 1 日，这里先排除不存在的日期。
    private static func isExistingDay(_ text: String) -> Bool {
        let parts = text.prefix { $0 != "T" }.split(separator: "-").map { Int($0) }
        // 1582 年以前系统按儒略历解释，闰年规则不同
        guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2],
              year > 1582, (1...12).contains(month) else { return true }
        let days = [31, isLeap(year) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= days[month - 1]
    }

    private static func isLeap(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    static func parse(input: String, format: UnixInputFormat) -> Date? {
        let text = normalized(input)
        guard !text.isEmpty else { return nil }
        switch format {
        case .seconds:
            guard let value = numericValue(text), supportedSeconds.contains(value) else { return nil }
            return Date(timeIntervalSince1970: value)
        case .milliseconds:
            guard let value = numericValue(text), supportedSeconds.contains(value / 1000) else { return nil }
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

    static func makeResult(date: Date, calendar: Calendar = .current) -> UnixTimeResult {
        let utcFormatter = ISO8601DateFormatter()
        utcFormatter.timeZone = TimeZone(identifier: "UTC")
        let localFormatter = ISO8601DateFormatter()
        localFormatter.timeZone = .current

        // 系统可能使用佛历、和历等，年内日序与闰年按公历算
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let dayOfYear = gregorian.ordinality(of: .day, in: .year, for: date) ?? 0
        let weekOfYear = calendar.component(.weekOfYear, from: date)
        let isLeapYear = isLeap(gregorian.component(.year, from: date))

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
            unixSeconds: Int64(date.timeIntervalSince1970.rounded(.down)),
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
