import Foundation

/// ISO 8601 所用的公历日期：1582 年以前也按现行闰年规则往前推，公元前 1 年记为 0 年。
/// `Calendar` 与 `ISO8601DateFormatter` 在 1582 年以前改用儒略历，与多数语言的结果差几天，因此自行换算。
struct CivilDate: Equatable {
    let year: Int
    let month: Int
    let day: Int
    /// 距 1970-01-01 的天数。
    let daysSinceEpoch: Int

    /// 日期不存在时返回 nil。
    init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month), day >= 1, day <= Self.length(of: month, in: year) else { return nil }
        self.year = year
        self.month = month
        self.day = day
        daysSinceEpoch = Self.days(before: year) + Self.days(before: month, in: year) + day - 1
    }

    init(date: Date, in timeZone: TimeZone) {
        let seconds = Int(date.timeIntervalSince1970.rounded(.down)) + timeZone.secondsFromGMT(for: date)
        self.init(daysSinceEpoch: Self.floorDivide(seconds, 86_400))
    }

    init(daysSinceEpoch: Int) {
        // 400 年一个周期，共 146097 天；估出的年份至多偏一年
        var year = 1970 + Self.floorDivide(daysSinceEpoch * 400, 146_097)
        while Self.days(before: year) > daysSinceEpoch { year -= 1 }
        while Self.days(before: year + 1) <= daysSinceEpoch { year += 1 }
        var rest = daysSinceEpoch - Self.days(before: year)
        var month = 1
        while rest >= Self.length(of: month, in: year) {
            rest -= Self.length(of: month, in: year)
            month += 1
        }
        self.year = year
        self.month = month
        day = rest + 1
        self.daysSinceEpoch = daysSinceEpoch
    }

    var isLeapYear: Bool { Self.isLeap(year) }

    var dayOfYear: Int { daysSinceEpoch - Self.days(before: year) + 1 }

    /// ISO 8601 周序：周一为一周之首，含当年第一个周四的那周为第 1 周；年初年末可能归入相邻年份。
    var isoWeek: Int {
        // 1970-01-01 是周四；取本周的周四，它在哪一年，这一周就归哪一年
        let weekday = Self.floorModulo(daysSinceEpoch + 3, 7)
        let thursday = CivilDate(daysSinceEpoch: daysSinceEpoch - weekday + 3)
        return (thursday.dayOfYear - 1) / 7 + 1
    }

    private static func isLeap(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    private static func length(of month: Int, in year: Int) -> Int {
        [31, isLeap(year) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
    }

    /// 1970-01-01 到 `year` 年元旦的天数。
    private static func days(before year: Int) -> Int {
        let previous = year - 1
        return previous * 365 + floorDivide(previous, 4) - floorDivide(previous, 100) + floorDivide(previous, 400) - 719_162
    }

    private static func days(before month: Int, in year: Int) -> Int {
        (1..<month).reduce(0) { $0 + length(of: $1, in: year) }
    }

    private static func floorDivide(_ value: Int, _ divisor: Int) -> Int {
        (value - floorModulo(value, divisor)) / divisor
    }

    private static func floorModulo(_ value: Int, _ divisor: Int) -> Int {
        let remainder = value % divisor
        return remainder < 0 ? remainder + divisor : remainder
    }
}
