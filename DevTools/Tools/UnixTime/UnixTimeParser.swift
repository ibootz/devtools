import Foundation

/// 输入格式，对应界面上的三段下拉。
enum UnixInputFormat: Int, CaseIterable, Identifiable {
    case seconds = 0
    case milliseconds = 1
    case iso8601 = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .seconds: return "时间戳（秒）"
        case .milliseconds: return "时间戳（毫秒）"
        case .iso8601: return "ISO 8601 日期"
        }
    }

    /// 输入无法按该格式解析时的提示。
    var errorMessage: String {
        switch self {
        case .seconds, .milliseconds: return "不是有效的时间戳或算式，或超出可换算的范围"
        case .iso8601: return "不是有效的日期，写法如 2024-02-29、2024-02-29 12:00:00 或 2024-02-29T12:00:00Z"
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

    /// 系统公历能正确换算的秒数范围（约公元前 4714 年至公元 506713 年）；超出后日期会被夹到边界。
    private static let supportedSeconds = -210_866_760_000.0...15_928_153_804_800.0

    /// 其他常用格式
    static let otherFormatStrings = [
        "EEEE, MMM d, yyyy",
        "MM/dd/yyyy",
        "yyyy-MM-dd",
        "MM-dd-yyyy HH:mm",
        "MMM d, h:mm a",
        "MMMM yyyy",
    ]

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

    /// ISO 8601 日期，可带时间与时区；年月日之后用 `T` 或空格分隔，秒可省略，没写时区按 `timeZone` 解释。
    static func parseISO(_ text: String, timeZone: TimeZone = .current) -> Date? {
        let pattern = /([+-]?\d{4,6})-(\d{2})-(\d{2})(?:[Tt ](\d{2}):(\d{2})(?::(\d{2})(\.\d+)?)?(?: ?([Zz]|[+-]\d{2}(?::?\d{2})?))?)?/
        guard let match = text.wholeMatch(of: pattern)?.output,
              let year = Int(match.1), let month = Int(match.2), let day = Int(match.3),
              let civil = CivilDate(year: year, month: month, day: day) else { return nil }
        let hour = match.4.flatMap { Int($0) } ?? 0
        let minute = match.5.flatMap { Int($0) } ?? 0
        let second = match.6.flatMap { Int($0) } ?? 0
        guard hour < 24, minute < 60, second < 60 else { return nil }
        let wall = Double(civil.daysSinceEpoch * 86_400 + hour * 3600 + minute * 60 + second)
            + (match.7.flatMap { Double("0" + $0) } ?? 0)

        let seconds: Double
        if let zone = match.8 {
            guard let offset = offsetSeconds(zone) else { return nil }
            seconds = wall - Double(offset)
        } else {
            // 先按标准时差估算时刻，再取那一刻的真实时差
            let estimate = wall - Double(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: wall)))
            seconds = wall - Double(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: estimate)))
        }
        return supportedSeconds.contains(seconds) ? Date(timeIntervalSince1970: seconds) : nil
    }

    /// `Z`、`+08`、`+0800`、`+08:00` → 与 UTC 相差的秒数。
    private static func offsetSeconds(_ zone: Substring) -> Int? {
        guard zone.uppercased() != "Z" else { return 0 }
        let digits = zone.dropFirst().filter { $0 != ":" }
        guard let hours = Int(digits.prefix(2)), let minutes = Int(digits.count > 2 ? digits.suffix(2) : "0"),
              hours < 24, minutes < 60 else { return nil }
        return (zone.first == "-" ? -1 : 1) * (hours * 3600 + minutes * 60)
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

    /// 自动识别：能按 ISO 8601 解析 → ISO 8601；数字落在 [start, end] → 秒；落在 [start×1000, end×1000] → 毫秒
    static func detectFormat(input: String, start: Double, end: Double) -> UnixInputFormat? {
        let text = normalized(input)
        guard !text.isEmpty else { return nil }
        // 「2024-01-15」同时也是合法的减法算式，先按日期认
        if parseISO(text) != nil { return .iso8601 }
        if let value = numericValue(text), value.isFinite {
            if value >= start && value <= end { return .seconds }
            if value >= start * 1000 && value <= end * 1000 { return .milliseconds }
        }
        return nil
    }

    // MARK: - 相对时间

    /// 手写单位：1 年 = 365 天、1 月 = 30 天；只输出最大的非零单位
    static func relativeString(from date: Date, to now: Date) -> String {
        let delta = now.timeIntervalSince1970 - date.timeIntervalSince1970
        let isPast = delta >= 0
        let d = Int64(abs(delta).rounded(.towardZero))

        guard d > 0 else { return "现在" }

        let value: Int64
        let unit: String
        if d < 60 {
            value = d; unit = "秒"
        } else if d < 3600 {
            value = d / 60; unit = "分钟"
        } else if d < 86400 {
            value = d / 3600; unit = "小时"
        } else if d < 2_592_000 {
            value = d / 86400; unit = "天"
        } else if d < 31_536_000 {
            value = d / 2_592_000; unit = "个月"
        } else {
            value = d / 31_536_000; unit = "年"
        }
        return "\(value) \(unit)\(isPast ? "前" : "后")"
    }

    // MARK: - 输出

    static func makeResult(date: Date, timeZone: TimeZone = .current) -> UnixTimeResult {
        let local = CivilDate(date: date, in: timeZone)
        return UnixTimeResult(
            date: date,
            utc: isoString(date, in: .gmt),
            local: isoString(date, in: timeZone),
            unixSeconds: Int64(date.timeIntervalSince1970.rounded(.down)),
            dayOfYear: local.dayOfYear,
            weekOfYear: local.isoWeek,
            isLeapYear: local.isLeapYear,
            otherFormats: otherFormatStrings.map { formatter($0, in: timeZone).string(from: date) }
        )
    }

    /// 时区列表每一行的格式
    static func format(date: Date, in timeZone: TimeZone) -> String {
        formatter("yyyy-MM-dd HH:mm:ss EEEE", in: timeZone, locale: "zh_CN").string(from: date)
    }

    /// 形如 `2024-02-29T12:00:00+08:00`，小数秒舍去。
    private static func isoString(_ date: Date, in timeZone: TimeZone) -> String {
        let civil = CivilDate(date: date, in: timeZone)
        let offset = timeZone.secondsFromGMT(for: date)
        let second = (Int(date.timeIntervalSince1970.rounded(.down)) + offset) - civil.daysSinceEpoch * 86_400
        let year = (civil.year < 0 ? "-" : "") + String(format: "%04d", abs(civil.year))
        var text = year + String(
            format: "-%02d-%02dT%02d:%02d:%02d", civil.month, civil.day, second / 3600, second / 60 % 60, second % 60
        )
        guard offset != 0 else { return text + "Z" }
        let size = abs(offset)
        text += (offset < 0 ? "-" : "+") + String(format: "%02d:%02d", size / 3600, size / 60 % 60)
        // 早年的地方平时带秒，如上海 1901 年以前为 +08:05:43
        return size % 60 == 0 ? text : text + String(format: ":%02d", size % 60)
    }

    private static func formatter(
        _ format: String, in timeZone: TimeZone, locale: String = "en_US_POSIX"
    ) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale)
        // 系统可能使用佛历、和历等；1582 年以前也按 ISO 8601 规定的公历往前推
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.gregorianStartDate = Date(timeIntervalSince1970: -1e14)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}
