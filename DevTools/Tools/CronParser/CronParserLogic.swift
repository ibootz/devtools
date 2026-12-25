import Foundation

/// Cron 解析错误。
enum CronParserError: Error, LocalizedError, Equatable {
    case emptyInput
    case invalidMacro(String)
    case wrongFieldCount(Int)
    case invalidField(field: String, value: String, reason: String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "请输入 Cron 表达式"
        case .invalidMacro(let macro):
            return "不支持的宏：\(macro)（支持 @yearly、@annually、@monthly、@weekly、@daily、@midnight、@hourly）"
        case .wrongFieldCount(let count):
            return "Cron 表达式需要 5 个字段（分 时 日 月 周），实际为 \(count) 个"
        case .invalidField(let field, let value, let reason):
            return "\(field)字段「\(value)」无效：\(reason)"
        }
    }
}

/// 解析后的 Cron 表达式（5 字段：分 时 日 月 周）。
struct CronExpression: Equatable {
    let raw: String
    /// 分钟集合 0...59。
    let minute: Set<Int>
    /// 小时集合 0...23。
    let hour: Set<Int>
    /// 日集合 1...31。
    let dayOfMonth: Set<Int>
    /// 月集合 1...12。
    let month: Set<Int>
    /// 星期集合 0...6（0 = 周日，6 = 周六）。
    let dayOfWeek: Set<Int>
    /// 日字段是否受限（不是以 `*` 开头）。
    let dayOfMonthRestricted: Bool
    /// 周字段是否受限（不是以 `*` 开头）。
    let dayOfWeekRestricted: Bool
    /// 宏展开后的标准 5 字段文本。
    let expanded: String

    /// 日与周是否同时受限（此时按 OR 语义匹配，否则按 AND 语义）。
    var usesDayOrSemantics: Bool { dayOfMonthRestricted && dayOfWeekRestricted }

    /// 「日」与「周」两个字段如何共同决定哪天执行。
    var dayRule: String {
        if usesDayOrSemantics { return "满足任一即执行" }
        switch (dayOfMonth.count == 31, dayOfWeek.count == 7) {
        case (true, true): return "每天都执行"
        case (false, true): return "只看日"
        case (true, false): return "只看周"
        case (false, false): return "同时满足才执行"
        }
    }

    /// 判断给定时间是否命中该表达式。
    func matches(date: Date, calendar: Calendar = Calendar.current) -> Bool {
        let components = calendar.dateComponents([.month, .day, .weekday, .hour, .minute], from: date)
        guard let month = components.month,
              let day = components.day,
              let weekday = components.weekday,
              let hour = components.hour,
              let minute = components.minute else {
            return false
        }
        return matches(month: month, day: day, weekday: weekday, hour: hour, minute: minute)
    }

    /// 判断单个月/日/星期/时/分是否命中。
    /// - Parameter weekday: 1 = 周日 ... 7 = 周六（与 `Calendar.component(.weekday, ...)` 一致）。
    func matches(month: Int, day: Int, weekday: Int, hour: Int, minute: Int) -> Bool {
        guard let dow = Self.weekdayIndex(fromCalendarWeekday: weekday) else { return false }
        guard self.minute.contains(minute),
              self.hour.contains(hour),
              self.month.contains(month) else {
            return false
        }
        return matchesDay(month: month, day: day, dayOfWeek: dow)
    }

    /// 计算从 `start` 之后的 `count` 次触发时间。
    /// - Parameters:
    ///   - start: 起始时间（结果严格晚于该时间）。
    ///   - count: 需要返回的次数。
    ///   - calendar: 注入的日历（其 `timeZone` 决定表达式按哪个时区解释）。
    func nextOccurrences(from start: Date, count: Int = 5, calendar: Calendar = Calendar.current) -> [Date] {
        guard count > 0 else { return [] }
        let minutes = minute.sorted()
        let hours = hour.sorted()
        guard !minutes.isEmpty, !hours.isEmpty else { return [] }

        // 截断到分钟并前进一分钟，得到严格晚于 start 的第一个候选分钟。
        // 直接在时间轴上截断：夏令时回拨时，由年月日时分反推会落到重复时刻的第一次。
        let second = calendar.component(.second, from: start)
        let searchStart = Date(
            timeIntervalSinceReferenceDate: start.timeIntervalSinceReferenceDate.rounded(.down) - Double(second) + 60
        )
        let searchComponents = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: searchStart
        )
        guard let startYear = searchComponents.year,
              let searchMonth = searchComponents.month,
              let searchDay = searchComponents.day,
              let searchHour = searchComponents.hour,
              let searchMinute = searchComponents.minute else {
            return []
        }

        var results: [Date] = []
        var dayDate = calendar.startOfDay(for: searchStart)
        let maxYears = 60
        let maxDays = 366 * maxYears

        for _ in 0..<maxDays {
            let dayComponents = calendar.dateComponents([.year, .month, .day, .weekday], from: dayDate)
            guard let year = dayComponents.year,
                  let month = dayComponents.month,
                  let day = dayComponents.day,
                  let weekday = dayComponents.weekday else {
                break
            }
            if year - startYear > maxYears { break }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayDate) else { break }
            let nextDayStart = calendar.startOfDay(for: nextDay)

            if let dow = Self.weekdayIndex(fromCalendarWeekday: weekday),
               matchesDay(month: month, day: day, dayOfWeek: dow) {
                // 夏令时回拨日有一段时刻出现两遍。cron(8)：每小时都跑的任务照常触发，其余任务只跑一次。
                if hours.count == 24, nextDayStart.timeIntervalSince(dayDate) > 86_400 {
                    var tick = Swift.max(dayDate, searchStart)
                    while tick < nextDayStart {
                        if self.minute.contains(calendar.component(.minute, from: tick)) {
                            results.append(tick)
                            if results.count >= count { return results }
                        }
                        tick += 60
                    }
                    dayDate = nextDayStart
                    continue
                }
                let isSearchDay = year == searchComponents.year
                    && month == searchMonth
                    && day == searchDay
                for hour in hours {
                    if isSearchDay && hour < searchHour { continue }
                    for minute in minutes {
                        if isSearchDay && hour == searchHour && minute < searchMinute { continue }
                        var candidate = DateComponents()
                        candidate.year = year
                        candidate.month = month
                        candidate.day = day
                        candidate.hour = hour
                        candidate.minute = minute
                        candidate.second = 0
                        candidate.nanosecond = 0
                        guard let date = calendar.date(from: candidate) else { continue }
                        // 跳过夏令时跳变导致被平移到别的时间点
                        let actual = calendar.dateComponents([.hour, .minute], from: date)
                        if actual.hour != hour || actual.minute != minute { continue }
                        guard date > start, date >= searchStart else { continue }
                        if let last = results.last, date <= last { continue }
                        results.append(date)
                        if results.count >= count { return results }
                    }
                }
            }
            dayDate = nextDayStart
        }
        return results
    }

    // MARK: - 匹配内部实现

    private func matchesDay(month: Int, day: Int, dayOfWeek dow: Int) -> Bool {
        guard self.month.contains(month) else { return false }
        let domMatch = dayOfMonth.contains(day)
        let dowMatch = self.dayOfWeek.contains(dow)
        if dayOfMonthRestricted && dayOfWeekRestricted {
            return domMatch || dowMatch
        }
        return domMatch && dowMatch
    }

    /// Calendar 的 weekday（1 = 周日 ... 7 = 周六）转为 Cron 星期（0 = 周日 ... 6 = 周六）。
    static func weekdayIndex(fromCalendarWeekday weekday: Int) -> Int? {
        guard weekday >= 1, weekday <= 7 else { return nil }
        return weekday - 1
    }
}

/// 纯函数：Cron 表达式解析。
enum CronParserLogic {

    static let monthNames = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
    static let weekdayNames = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]

    /// 支持的宏（小写键）→ 标准 5 字段文本。
    static let macros: [String: String] = [
        "@yearly": "0 0 1 1 *",
        "@annually": "0 0 1 1 *",
        "@monthly": "0 0 1 * *",
        "@weekly": "0 0 * * 0",
        "@daily": "0 0 * * *",
        "@midnight": "0 0 * * *",
        "@hourly": "0 * * * *",
    ]

    static func parse(_ expression: String) throws -> CronExpression {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CronParserError.emptyInput }

        let expanded: String
        if trimmed.hasPrefix("@") {
            guard let expansion = macros[trimmed.lowercased()] else {
                throw CronParserError.invalidMacro(trimmed)
            }
            expanded = expansion
        } else {
            expanded = trimmed
        }

        let fields = expanded
            .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r\n" })
            .map(String.init)
        guard fields.count == 5 else { throw CronParserError.wrongFieldCount(fields.count) }

        let minute = try parseField(fields[0], name: "分钟", min: 0, max: 59, names: nil)
        let hour = try parseField(fields[1], name: "小时", min: 0, max: 23, names: nil)
        let dayOfMonth = try parseField(fields[2], name: "日", min: 1, max: 31, names: nil)
        let monthNamesMap = Dictionary(uniqueKeysWithValues: monthNames.enumerated().map { ($1, $0 + 1) })
        let month = try parseField(fields[3], name: "月", min: 1, max: 12, names: monthNamesMap)
        let weekdayMap = Dictionary(uniqueKeysWithValues: weekdayNames.enumerated().map { ($1, $0) })
        let dayOfWeek = try parseField(
            fields[4],
            name: "星期",
            min: 0,
            max: 7,
            names: weekdayMap,
            mapSevenToZero: true
        )

        return CronExpression(
            raw: trimmed,
            minute: minute,
            hour: hour,
            dayOfMonth: dayOfMonth,
            month: month,
            dayOfWeek: dayOfWeek,
            dayOfMonthRestricted: !fields[2].hasPrefix("*"),
            dayOfWeekRestricted: !fields[4].hasPrefix("*"),
            expanded: fields.joined(separator: " ")
        )
    }

    /// 便捷方法：解析表达式并直接计算后续触发时间。
    static func nextOccurrences(
        _ expression: String,
        from start: Date,
        count: Int = 5,
        calendar: Calendar = Calendar.current
    ) throws -> [Date] {
        try parse(expression).nextOccurrences(from: start, count: count, calendar: calendar)
    }

    /// 字段取值的可读写法：取满时用 `all`，三个及以上连续的值写成区间。
    static func describe(
        _ values: Set<Int>,
        of range: ClosedRange<Int>,
        all: String,
        name: (Int) -> String = { String($0) }
    ) -> String {
        guard values.count < range.count else { return all }
        var runs: [ClosedRange<Int>] = []
        for value in values.sorted() {
            if let last = runs.last, last.upperBound + 1 == value {
                runs[runs.count - 1] = last.lowerBound...value
            } else {
                runs.append(value...value)
            }
        }
        return runs.flatMap { run in
            run.count > 2 ? ["\(name(run.lowerBound))–\(name(run.upperBound))"] : run.map(name)
        }.joined(separator: "、")
    }

    /// 月份数字对应的中文名称（供界面展示）。
    static func monthName(for month: Int) -> String {
        (1...12).contains(month) ? "\(month) 月" : "\(month)"
    }

    /// Cron 星期数字（0 = 周日）对应的中文名称（供界面展示）。
    static func weekdayName(for weekday: Int) -> String {
        guard weekday >= 0, weekday <= 6 else { return "\(weekday)" }
        return ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][weekday]
    }

    // MARK: - 字段解析

    private static func parseField(
        _ text: String,
        name: String,
        min: Int,
        max: Int,
        names: [String: Int]?,
        mapSevenToZero: Bool = false
    ) throws -> Set<Int> {
        guard !text.isEmpty else {
            throw CronParserError.invalidField(field: name, value: text, reason: "字段为空")
        }
        var result = Set<Int>()
        let items = text.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        for item in items {
            guard !item.isEmpty else {
                throw CronParserError.invalidField(field: name, value: text, reason: "列表中存在空项")
            }
            var base = item
            var step = 1
            var hasStep = false
            if let slash = item.firstIndex(of: "/") {
                base = String(item[..<slash])
                let stepText = String(item[item.index(after: slash)...])
                guard let parsedStep = unsignedInt(stepText), parsedStep > 0 else {
                    throw CronParserError.invalidField(field: name, value: item, reason: "步长必须是正整数")
                }
                // 步长超过取值范围时只命中起点；先夹住，避免累加溢出
                step = Swift.min(parsedStep, max + 1)
                hasStep = true
            }
            let range: ClosedRange<Int>
            if base == "*" {
                range = min...max
            } else if let dash = base.firstIndex(of: "-"),
                      dash != base.startIndex,
                      base.index(after: dash) != base.endIndex {
                let lowText = String(base[..<dash])
                let highText = String(base[base.index(after: dash)...])
                let low = try parseValue(lowText, field: name, min: min, max: max, names: names)
                let high = try parseValue(highText, field: name, min: min, max: max, names: names)
                guard low <= high else {
                    throw CronParserError.invalidField(field: name, value: item, reason: "范围起点大于终点")
                }
                range = low...high
            } else {
                let value = try parseValue(base, field: name, min: min, max: max, names: names)
                range = hasStep ? (value...max) : (value...value)
            }
            var current = range.lowerBound
            while current <= range.upperBound {
                let mapped = (mapSevenToZero && current == 7) ? 0 : current
                result.insert(mapped)
                current += step
            }
        }
        return result
    }

    /// 只接受纯数字；`Int(_:)` 还会接受正负号。
    private static func unsignedInt(_ text: String) -> Int? {
        guard text.utf8.allSatisfy({ (0x30...0x39).contains($0) }) else { return nil }
        return Int(text)
    }

    private static func parseValue(
        _ raw: String,
        field: String,
        min: Int,
        max: Int,
        names: [String: Int]?
    ) throws -> Int {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else {
            throw CronParserError.invalidField(field: field, value: raw, reason: "值为空")
        }
        let upper = text.uppercased()
        if let names, let named = names[upper] {
            return named
        }
        guard let value = unsignedInt(text) else {
            throw CronParserError.invalidField(field: field, value: raw, reason: "不是有效的数字或名称")
        }
        guard value >= min, value <= max else {
            throw CronParserError.invalidField(
                field: field,
                value: raw,
                reason: "超出允许范围 \(min)-\(max)"
            )
        }
        return value
    }
}
