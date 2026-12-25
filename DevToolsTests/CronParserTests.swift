import XCTest
@testable import DevTools

final class CronParserTests: XCTestCase {

    // MARK: - 辅助

    private func utcCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func isoDate(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        guard let date = formatter.date(from: text) else {
            fatalError("无效的 ISO8601 时间：\(text)")
        }
        return date
    }

    private func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    private func assertInvalidField(
        _ expression: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try CronParserLogic.parse(expression), "应拒绝：\(expression)", file: file, line: line) { error in
            guard let cronError = error as? CronParserError, case .invalidField = cronError else {
                XCTFail("\(expression) 应抛 invalidField，实际：\(error)", file: file, line: line)
                return
            }
        }
    }

    // MARK: - 解析

    func testParseBasicStepAndRange() throws {
        let expr = try CronParserLogic.parse("*/5 9-17 * * 1-5")
        XCTAssertEqual(expr.minute, Set(stride(from: 0, through: 55, by: 5)))
        XCTAssertEqual(expr.hour, Set(9...17))
        XCTAssertEqual(expr.dayOfMonth, Set(1...31))
        XCTAssertEqual(expr.month, Set(1...12))
        XCTAssertEqual(expr.dayOfWeek, Set(1...5))
        XCTAssertFalse(expr.dayOfMonthRestricted)
        XCTAssertTrue(expr.dayOfWeekRestricted)
        XCTAssertFalse(expr.usesDayOrSemantics)
        XCTAssertEqual(expr.expanded, "*/5 9-17 * * 1-5")
        XCTAssertEqual(expr.raw, "*/5 9-17 * * 1-5")

        let everyMinute = try CronParserLogic.parse("  *   *  *  *  *  ")
        XCTAssertEqual(everyMinute.minute.count, 60)
        XCTAssertEqual(everyMinute.hour.count, 24)
        XCTAssertEqual(everyMinute.dayOfMonth.count, 31)
        XCTAssertEqual(everyMinute.month.count, 12)
        XCTAssertEqual(everyMinute.dayOfWeek.count, 7)
        XCTAssertEqual(everyMinute.expanded, "* * * * *")
        XCTAssertFalse(everyMinute.dayOfMonthRestricted)
        XCTAssertFalse(everyMinute.dayOfWeekRestricted)
        XCTAssertFalse(everyMinute.usesDayOrSemantics)
    }

    func testParseListsNamesAndStepRanges() throws {
        let expr = try CronParserLogic.parse("0,15,30 1-5/2 1,15 JAN-MAR/2 MON,WED-FRI")
        XCTAssertEqual(expr.minute, [0, 15, 30])
        XCTAssertEqual(expr.hour, [1, 3, 5])
        XCTAssertEqual(expr.dayOfMonth, [1, 15])
        XCTAssertEqual(expr.month, [1, 3])
        XCTAssertEqual(expr.dayOfWeek, [1, 3, 4, 5])
        XCTAssertTrue(expr.usesDayOrSemantics)
        XCTAssertEqual(expr.expanded, "0,15,30 1-5/2 1,15 JAN-MAR/2 MON,WED-FRI")

        // 名称大小写不敏感
        let lower = try CronParserLogic.parse("0 0 * jan-dec sun-sat")
        XCTAssertEqual(lower.month, Set(1...12))
        XCTAssertEqual(lower.dayOfWeek, Set(0...6))

        // 单值加步长：从起点到字段最大值
        let singleStep = try CronParserLogic.parse("5/15 * * * *")
        XCTAssertEqual(singleStep.minute, [5, 20, 35, 50])
        let hourStep = try CronParserLogic.parse("0 2/6 * * *")
        XCTAssertEqual(hourStep.hour, [2, 8, 14, 20])

        // 星期 7 映射到 0（周日）
        let sunday = try CronParserLogic.parse("0 12 * * 7")
        XCTAssertEqual(sunday.dayOfWeek, [0])
        let sundayRange = try CronParserLogic.parse("0 12 * * 5-7")
        XCTAssertEqual(sundayRange.dayOfWeek, [0, 5, 6])
        let iSun = try CronParserLogic.parse("0 12 * * SUN")
        XCTAssertEqual(iSun.dayOfWeek, [0])
        let iSat = try CronParserLogic.parse("0 12 * * SAT")
        XCTAssertEqual(iSat.dayOfWeek, [6])
        let iFeb = try CronParserLogic.parse("0 0 1 FEB *")
        XCTAssertEqual(iFeb.month, [2])
    }

    func testParseMacros() throws {
        let daily = try CronParserLogic.parse("@daily")
        XCTAssertEqual(daily.expanded, "0 0 * * *")
        XCTAssertEqual(daily.minute, [0])
        XCTAssertEqual(daily.hour, [0])
        XCTAssertEqual(daily.dayOfMonth.count, 31)
        XCTAssertEqual(daily.dayOfWeek.count, 7)

        XCTAssertEqual(try CronParserLogic.parse("@midnight").expanded, "0 0 * * *")
        XCTAssertEqual(try CronParserLogic.parse("  @DAILY  ").expanded, "0 0 * * *")

        let hourly = try CronParserLogic.parse("@hourly")
        XCTAssertEqual(hourly.expanded, "0 * * * *")
        XCTAssertEqual(hourly.minute, [0])
        XCTAssertEqual(hourly.hour.count, 24)

        let weekly = try CronParserLogic.parse("@weekly")
        XCTAssertEqual(weekly.expanded, "0 0 * * 0")
        XCTAssertEqual(weekly.dayOfWeek, [0])

        let monthly = try CronParserLogic.parse("@monthly")
        XCTAssertEqual(monthly.expanded, "0 0 1 * *")
        XCTAssertEqual(monthly.dayOfMonth, [1])

        let yearly = try CronParserLogic.parse("@yearly")
        XCTAssertEqual(yearly.expanded, "0 0 1 1 *")
        XCTAssertEqual(yearly.month, [1])
        XCTAssertEqual(yearly.dayOfMonth, [1])
        XCTAssertEqual(try CronParserLogic.parse("@annually").expanded, yearly.expanded)

        XCTAssertEqual(try CronParserLogic.parse("@weekly").nextOccurrences(from: isoDate("2026-01-01T00:00:00Z"), count: 1, calendar: utcCalendar()).map(isoString), ["2026-01-04T00:00:00Z"])
    }

    func testInvalidExpressionsThrow() {
        XCTAssertThrowsError(try CronParserLogic.parse("")) { error in
            XCTAssertEqual(error as? CronParserError, .emptyInput)
        }
        XCTAssertThrowsError(try CronParserLogic.parse("   \n ")) { error in
            XCTAssertEqual(error as? CronParserError, .emptyInput)
        }
        XCTAssertThrowsError(try CronParserLogic.parse("1 2 3 4")) { error in
            XCTAssertEqual(error as? CronParserError, .wrongFieldCount(4))
        }
        XCTAssertThrowsError(try CronParserLogic.parse("1 2 3 4 5 6")) { error in
            XCTAssertEqual(error as? CronParserError, .wrongFieldCount(6))
        }
        XCTAssertThrowsError(try CronParserLogic.parse("@reboot")) { error in
            XCTAssertEqual(error as? CronParserError, .invalidMacro("@reboot"))
        }
        XCTAssertThrowsError(try CronParserLogic.parse("@every 5m")) { error in
            XCTAssertEqual(error as? CronParserError, .invalidMacro("@every 5m"))
        }

        let invalidFields = [
            "60 * * * *",
            "* 24 * * *",
            "* * 0 * *",
            "* * 32 * *",
            "* * * 0 *",
            "* * * 13 *",
            "* * * * 8",
            "* * * * 0-8",
            "*/0 * * * *",
            "5-2 * * * *",
            "abc * * * *",
            "* * * FOO *",
            "* * * * MON-",
            "1,,2 * * * *",
            "*/5/2 * * * *",
            "-1 * * * *",
            "1-2-3 * * * *",
            "5/ * * * *",
            "*/ * * * *",
            "* * * * MON-TUE-FRI",
        ]
        for expression in invalidFields {
            assertInvalidField(expression)
        }

        // 多字段的表达式字段数不对时抛 wrongFieldCount
        XCTAssertThrowsError(try CronParserLogic.parse("* * * * * extra")) { error in
            XCTAssertEqual(error as? CronParserError, .wrongFieldCount(6))
        }
    }

    // MARK: - 匹配与计算

    func testNextOccurrencesEveryFiveMinutes() throws {
        let calendar = utcCalendar()
        let expression = try CronParserLogic.parse("*/5 * * * *")

        let fromOddSecond = expression.nextOccurrences(from: isoDate("2026-01-01T00:02:30Z"), count: 4, calendar: calendar)
        XCTAssertEqual(fromOddSecond.map(isoString), [
            "2026-01-01T00:05:00Z",
            "2026-01-01T00:10:00Z",
            "2026-01-01T00:15:00Z",
            "2026-01-01T00:20:00Z",
        ])

        // 结果严格晚于 start：恰在触发分钟上时取下一次
        let exact = expression.nextOccurrences(from: isoDate("2026-01-01T00:05:00Z"), count: 2, calendar: calendar)
        XCTAssertEqual(exact.map(isoString), ["2026-01-01T00:10:00Z", "2026-01-01T00:15:00Z"])

        // start 位于 59 秒时仍取下一分钟
        let almost = try CronParserLogic.nextOccurrences(
            "0 0 * * *",
            from: isoDate("2025-12-31T23:59:59Z"),
            count: 1,
            calendar: calendar
        )
        XCTAssertEqual(almost.map(isoString), ["2026-01-01T00:00:00Z"])

        // count 为 0 返回空数组
        XCTAssertTrue(expression.nextOccurrences(from: isoDate("2026-01-01T00:00:00Z"), count: 0, calendar: calendar).isEmpty)
        XCTAssertTrue(expression.nextOccurrences(from: isoDate("2026-01-01T00:00:00Z"), count: -3, calendar: calendar).isEmpty)

        // 跨天与跨月
        let midnight = try CronParserLogic.parse("0 0 1 * *")
        let monthStarts = midnight.nextOccurrences(from: isoDate("2026-01-15T00:00:00Z"), count: 3, calendar: calendar)
        XCTAssertEqual(monthStarts.map(isoString), [
            "2026-02-01T00:00:00Z",
            "2026-03-01T00:00:00Z",
            "2026-04-01T00:00:00Z",
        ])
    }

    func testNextOccurrencesTimeZoneInjection() throws {
        let start = isoDate("2026-01-01T00:00:00Z")
        let utc = utcCalendar()
        var shanghai = Calendar(identifier: .gregorian)
        shanghai.timeZone = TimeZone(identifier: "Asia/Shanghai")!

        let utcDates = try CronParserLogic.nextOccurrences("0 9 * * *", from: start, count: 2, calendar: utc)
        XCTAssertEqual(utcDates.map(isoString), [
            "2026-01-01T09:00:00Z",
            "2026-01-02T09:00:00Z",
        ])

        // 上海时区 09:00 = UTC 01:00
        let shanghaiDates = try CronParserLogic.nextOccurrences("0 9 * * *", from: start, count: 2, calendar: shanghai)
        XCTAssertEqual(shanghaiDates.map(isoString), [
            "2026-01-01T01:00:00Z",
            "2026-01-02T01:00:00Z",
        ])

        // 时区决定“日/星期”的归属：上海时间已是 1 月 2 日周五凌晨时，UTC 仍是 1 月 1 日周四
        let fridayInShanghai = try CronParserLogic.nextOccurrences(
            "0 0 * * 5",
            from: isoDate("2026-01-01T16:30:00Z"),
            count: 1,
            calendar: shanghai
        )
        // 上海本地时间为 2026-01-02 00:30（周五），下一个周五 00:00 是 2026-01-09 00:00（上海）= 2026-01-08T16:00Z
        XCTAssertEqual(fridayInShanghai.map(isoString), ["2026-01-08T16:00:00Z"])

        let fridayInUTC = try CronParserLogic.nextOccurrences(
            "0 0 * * 5",
            from: isoDate("2026-01-01T16:30:00Z"),
            count: 1,
            calendar: utc
        )
        // UTC 下 2026-01-01 仍是周四，下一个周五 00:00 UTC 为 2026-01-02T00:00:00Z
        XCTAssertEqual(fridayInUTC.map(isoString), ["2026-01-02T00:00:00Z"])
    }

    func testDayOfMonthOrDayOfWeekSemantics() throws {
        let calendar = utcCalendar()
        let start = isoDate("2026-01-01T00:00:00Z")

        // 日（13 号）与周（周五）同时受限 → OR：既匹配每月 13 号，也匹配每个周五
        let orExpr = try CronParserLogic.parse("0 0 13 * 5")
        XCTAssertTrue(orExpr.dayOfMonthRestricted)
        XCTAssertTrue(orExpr.dayOfWeekRestricted)
        XCTAssertTrue(orExpr.usesDayOrSemantics)
        let orDates = orExpr.nextOccurrences(from: start, count: 5, calendar: calendar)
        XCTAssertEqual(orDates.map(isoString), [
            "2026-01-02T00:00:00Z", // 周五
            "2026-01-09T00:00:00Z", // 周五
            "2026-01-13T00:00:00Z", // 13 号（周二）
            "2026-01-16T00:00:00Z", // 周五
            "2026-01-23T00:00:00Z", // 周五
        ])

        // 仅日字段受限 → 只按日匹配
        let domOnly = try CronParserLogic.parse("0 0 13 * *")
        XCTAssertTrue(domOnly.dayOfMonthRestricted)
        XCTAssertFalse(domOnly.dayOfWeekRestricted)
        XCTAssertFalse(domOnly.usesDayOrSemantics)
        XCTAssertEqual(domOnly.nextOccurrences(from: start, count: 3, calendar: calendar).map(isoString), [
            "2026-01-13T00:00:00Z",
            "2026-02-13T00:00:00Z",
            "2026-03-13T00:00:00Z",
        ])

        // 周字段以 * 开头（*/2）不算受限：与日字段仍按 AND 语义
        let starStep = try CronParserLogic.parse("0 0 */2 * 5")
        XCTAssertFalse(starStep.dayOfMonthRestricted)
        XCTAssertTrue(starStep.dayOfWeekRestricted)
        XCTAssertFalse(starStep.usesDayOrSemantics)
        // 偶数日字段（*/2 从 1 起为奇数日 1,3,5...）与周五取交集
        XCTAssertEqual(starStep.nextOccurrences(from: start, count: 3, calendar: calendar).map(isoString), [
            "2026-01-09T00:00:00Z",
            "2026-01-23T00:00:00Z",
            "2026-02-13T00:00:00Z",
        ])

        // 同时受限时，OR 语义也作用于 matches()
        let orMatches = orExpr
        XCTAssertTrue(orMatches.matches(month: 2, day: 13, weekday: 2, hour: 0, minute: 0)) // 日命中
        XCTAssertTrue(orMatches.matches(month: 2, day: 14, weekday: 6, hour: 0, minute: 0)) // 周五命中
        XCTAssertFalse(orMatches.matches(month: 2, day: 14, weekday: 2, hour: 0, minute: 0)) // 均不命中
    }

    func testSundayAsSevenAndWeekdayMatching() throws {
        let calendar = utcCalendar()

        let sunday = try CronParserLogic.parse("0 12 * * 7")
        XCTAssertEqual(sunday.dayOfWeek, [0])
        let sundays = sunday.nextOccurrences(from: isoDate("2026-01-01T00:00:00Z"), count: 3, calendar: calendar)
        XCTAssertEqual(sundays.map(isoString), [
            "2026-01-04T12:00:00Z",
            "2026-01-11T12:00:00Z",
            "2026-01-18T12:00:00Z",
        ])

        // 2026-01-01 是周四（Calendar weekday = 5），2026-01-02 是周五（weekday = 6）
        let workday = try CronParserLogic.parse("30 4 * * *")
        XCTAssertTrue(workday.matches(month: 1, day: 1, weekday: 5, hour: 4, minute: 30))
        XCTAssertFalse(workday.matches(month: 1, day: 1, weekday: 5, hour: 4, minute: 31))
        XCTAssertFalse(workday.matches(month: 1, day: 1, weekday: 5, hour: 5, minute: 30))

        let marchOnly = try CronParserLogic.parse("30 4 * 3 *")
        XCTAssertTrue(marchOnly.matches(month: 3, day: 1, weekday: 5, hour: 4, minute: 30))
        XCTAssertFalse(marchOnly.matches(month: 2, day: 1, weekday: 5, hour: 4, minute: 30))

        let friday = try CronParserLogic.parse("30 4 * * 5")
        XCTAssertTrue(friday.matches(month: 1, day: 2, weekday: 6, hour: 4, minute: 30))
        XCTAssertFalse(friday.matches(month: 1, day: 1, weekday: 5, hour: 4, minute: 30))
        XCTAssertFalse(friday.matches(month: 1, day: 2, weekday: 0, hour: 4, minute: 30))

        // 使用 Date 重载（UTC 日历）
        XCTAssertTrue(friday.matches(date: isoDate("2026-01-02T04:30:00Z"), calendar: calendar))
        XCTAssertFalse(friday.matches(date: isoDate("2026-01-03T04:30:00Z"), calendar: calendar))
        XCTAssertTrue(friday.matches(date: isoDate("2026-01-02T04:30:30Z"), calendar: calendar)) // 秒不影响匹配
        XCTAssertEqual(CronExpression.weekdayIndex(fromCalendarWeekday: 1), 0)
        XCTAssertEqual(CronExpression.weekdayIndex(fromCalendarWeekday: 7), 6)
        XCTAssertNil(CronExpression.weekdayIndex(fromCalendarWeekday: 0))
        XCTAssertNil(CronExpression.weekdayIndex(fromCalendarWeekday: 8))
    }

    func testImpossibleAndLeapYearSchedules() throws {
        let calendar = utcCalendar()
        let start = isoDate("2026-01-01T00:00:00Z")

        let leapDates = try CronParserLogic.nextOccurrences("0 0 29 2 *", from: start, count: 3, calendar: calendar)
        XCTAssertEqual(leapDates.map(isoString), [
            "2028-02-29T00:00:00Z",
            "2032-02-29T00:00:00Z",
            "2036-02-29T00:00:00Z",
        ])

        // 2 月 31 日不存在：在 60 年搜索窗口内没有结果，返回空数组而不死循环
        let impossible = try CronParserLogic.nextOccurrences("0 0 31 2 *", from: start, count: 3, calendar: calendar)
        XCTAssertTrue(impossible.isEmpty)

        // 2 月 30 日同样不可达
        let impossible29 = try CronParserLogic.parse("0 0 30 2 *").nextOccurrences(from: start, count: 1, calendar: calendar)
        XCTAssertTrue(impossible29.isEmpty)
    }

    func testDayRuleDescribesHowFieldsCombine() throws {
        for (expression, rule) in [
            ("0 0 * * *", "每天都执行"), ("0 0 13 * *", "只看日"), ("0 9 * * 1-5", "只看周"),
            ("0 0 13 * 5", "满足任一即执行"), ("0 0 */2 * 5", "同时满足才执行"),
        ] {
            XCTAssertEqual(try CronParserLogic.parse(expression).dayRule, rule, expression)
        }
    }

    func testDescribeCollapsesRuns() throws {
        let expression = try CronParserLogic.parse("0-10,30,31 */6 * 1,3-5 0,2-6")
        XCTAssertEqual(CronParserLogic.describe(expression.minute, of: 0...59, all: "每分钟"), "0–10、30、31")
        XCTAssertEqual(CronParserLogic.describe(expression.hour, of: 0...23, all: "每小时"), "0、6、12、18")
        XCTAssertEqual(CronParserLogic.describe(expression.dayOfMonth, of: 1...31, all: "不限"), "不限")
        XCTAssertEqual(
            CronParserLogic.describe(expression.month, of: 1...12, all: "每月", name: CronParserLogic.monthName),
            "1 月、3 月–5 月"
        )
        XCTAssertEqual(
            CronParserLogic.describe(expression.dayOfWeek, of: 0...6, all: "不限", name: CronParserLogic.weekdayName),
            "周日、周二–周六"
        )
    }

    func testNameHelpersAndToolMetadata() {
        XCTAssertEqual(CronParserLogic.monthName(for: 1), "1 月")
        XCTAssertEqual(CronParserLogic.monthName(for: 12), "12 月")
        XCTAssertEqual(CronParserLogic.monthName(for: 13), "13")
        XCTAssertEqual(CronParserLogic.weekdayName(for: 0), "周日")
        XCTAssertEqual(CronParserLogic.weekdayName(for: 6), "周六")
        XCTAssertEqual(CronParserLogic.weekdayName(for: 7), "7")
        XCTAssertEqual(CronParserLogic.monthNames.count, 12)
        XCTAssertEqual(CronParserLogic.weekdayNames.count, 7)

        let tool = CronParserTool.tool
        XCTAssertEqual(tool.id, "cronparser")
        XCTAssertEqual(tool.name, "Cron 表达式解析")
        XCTAssertEqual(tool.subtitle, "解析 crontab 表达式并查看即将运行的时间")
        XCTAssertEqual(tool.icon, "calendar.badge.clock")
        XCTAssertEqual(tool.category, .inspector)
        XCTAssertEqual(tool.keywords, ["Cron", "Crontab", "定时"])
    }

    func testHugeStepDoesNotOverflow() throws {
        let expression = try CronParserLogic.parse("5/9223372036854775807 * */9223372036854775807 2/100 7/9")
        XCTAssertEqual(expression.minute, [5])
        XCTAssertEqual(expression.dayOfMonth, [1])
        XCTAssertEqual(expression.month, [2])
        XCTAssertEqual(expression.dayOfWeek, [0])
    }

    func testSignedNumbersAreRejected() {
        for expression in ["+5 * * * *", "*/+5 * * * *", "-0 * * * *", "1-+5 * * * *", "0 0 L * *", "0 0 ? * *", "0 0 * * 5#2"] {
            assertInvalidField(expression)
        }
    }

    func testCRLFSeparatesFieldsLikeLF() throws {
        XCTAssertEqual(try CronParserLogic.parse("0 0\r\n1 * *\r\n").expanded, "0 0 1 * *")
    }

    func testDaylightSavingTransitions() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        func next(_ expression: String, _ start: String, _ count: Int) throws -> [String] {
            try CronParserLogic.nextOccurrences(expression, from: isoDate(start), count: count, calendar: newYork).map(isoString)
        }

        // 2026-11-01 01:00–02:00 出现两遍：每小时都跑的任务在多出来的一小时里照常触发
        XCTAssertEqual(try next("30 * * * *", "2026-11-01T05:00:00Z", 3), [
            "2026-11-01T05:30:00Z", // 01:30 EDT
            "2026-11-01T06:30:00Z", // 01:30 EST
            "2026-11-01T07:30:00Z", // 02:30 EST
        ])
        // 从多出来的那一小时中间开始找
        XCTAssertEqual(try next("*/20 * * * *", "2026-11-01T06:10:00Z", 3), [
            "2026-11-01T06:20:00Z", "2026-11-01T06:40:00Z", "2026-11-01T07:00:00Z",
        ])
        // 固定时刻的任务只跑一次
        XCTAssertEqual(try next("30 1 * * *", "2026-11-01T04:00:00Z", 2), [
            "2026-11-01T05:30:00Z", "2026-11-02T06:30:00Z",
        ])
        // 2026-03-08 02:00–03:00 不存在，跳过
        XCTAssertEqual(try next("30 2 * * *", "2026-03-08T00:00:00Z", 1), ["2026-03-09T06:30:00Z"])
        XCTAssertEqual(try next("30 * * * *", "2026-03-08T06:00:00Z", 2), [
            "2026-03-08T06:30:00Z", "2026-03-08T07:30:00Z",
        ])
    }

    func testStepListsAndMonthEnd() throws {
        // 期望值来自按 crontab(5) 独立实现的 python 逐分钟穷举
        XCTAssertEqual(try CronParserLogic.parse("*/7 1-5,10 * * *").minute, [0, 7, 14, 21, 28, 35, 42, 49, 56])
        XCTAssertEqual(try CronParserLogic.parse("*/7 1-5,10 * * *").hour, [1, 2, 3, 4, 5, 10])
        XCTAssertEqual(
            try CronParserLogic.nextOccurrences("0 0 31 * *", from: isoDate("2026-01-31T00:00:00Z"), count: 3, calendar: utcCalendar()).map(isoString),
            ["2026-03-31T00:00:00Z", "2026-05-31T00:00:00Z", "2026-07-31T00:00:00Z"]
        )
        // 2100 年不是闰年
        XCTAssertEqual(
            try CronParserLogic.nextOccurrences("0 0 29 2 *", from: isoDate("2096-03-01T00:00:00Z"), count: 1, calendar: utcCalendar()).map(isoString),
            ["2104-02-29T00:00:00Z"]
        )
    }
}
