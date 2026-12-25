import XCTest
@testable import DevTools

final class UnixTimeTests: XCTestCase {

    // MARK: - 输入归一化

    func testNormalizedTrimAndCommas() {
        XCTAssertEqual(UnixTimeParser.normalized("  1,700,000,000 \n"), "1700000000")
        XCTAssertEqual(UnixTimeParser.normalized(""), "")
    }

    // MARK: - 数字与算式

    func testNumericValuePlain() {
        XCTAssertEqual(UnixTimeParser.numericValue("1700000000"), 1_700_000_000)
        XCTAssertNil(UnixTimeParser.numericValue("abc"))
    }

    func testNumericValueExpressions() {
        XCTAssertEqual(UnixTimeParser.numericValue("1000+86400"), 87_400)
        XCTAssertEqual(UnixTimeParser.numericValue("10*60"), 600)
        XCTAssertEqual(UnixTimeParser.numericValue("100-1"), 99)
        XCTAssertEqual(UnixTimeParser.numericValue("100/4"), 25)
        // 非白名单字符按 Double 解析失败
        XCTAssertNil(UnixTimeParser.numericValue("1+abc"))
        XCTAssertNil(UnixTimeParser.numericValue("(1+2)"))
    }

    // MARK: - 解析

    func testParseSeconds() {
        let date = UnixTimeParser.parse(input: "1700000000", format: .seconds)
        XCTAssertEqual(date, Date(timeIntervalSince1970: 1_700_000_000))
    }

    func testParseMillisecondsTruncatesFraction() {
        let date = UnixTimeParser.parse(input: "1700000000999", format: .milliseconds)
        XCTAssertEqual(date, Date(timeIntervalSince1970: 1_700_000_000))
    }

    func testParseISO8601() {
        let plain = UnixTimeParser.parse(input: "2024-02-29T12:00:00Z", format: .iso8601)
        XCTAssertEqual(plain, Date(timeIntervalSince1970: 1_709_208_000))

        let fraction = UnixTimeParser.parse(input: "2024-02-29T12:00:00.500Z", format: .iso8601)
        XCTAssertEqual(fraction?.timeIntervalSince1970 ?? 0, 1_709_208_000.5, accuracy: 0.001)
    }

    func testParseInvalidInputs() {
        XCTAssertNil(UnixTimeParser.parse(input: "", format: .seconds))
        XCTAssertNil(UnixTimeParser.parse(input: "   ", format: .milliseconds))
        XCTAssertNil(UnixTimeParser.parse(input: "abc", format: .seconds))
        XCTAssertNil(UnixTimeParser.parse(input: "1/0", format: .seconds))
        XCTAssertNil(UnixTimeParser.parse(input: "not-a-date", format: .iso8601))
    }

    // MARK: - 自动识别

    func testDetectFormatSeconds() {
        XCTAssertEqual(
            UnixTimeParser.detectFormat(input: "1700000000", start: 946_684_800, end: 32_503_593_600),
            .seconds
        )
    }

    func testDetectFormatMilliseconds() {
        XCTAssertEqual(
            UnixTimeParser.detectFormat(input: "1700000000000", start: 946_684_800, end: 32_503_593_600),
            .milliseconds
        )
    }

    func testDetectFormatISO8601() {
        XCTAssertEqual(
            UnixTimeParser.detectFormat(input: "2024-02-29T12:00:00Z", start: 946_684_800, end: 32_503_593_600),
            .iso8601
        )
    }

    func testDetectFormatOutOfRangeAndInvalid() {
        XCTAssertNil(
            UnixTimeParser.detectFormat(input: "42", start: 946_684_800, end: 32_503_593_600)
        )
        XCTAssertNil(
            UnixTimeParser.detectFormat(input: "hello world", start: 946_684_800, end: 32_503_593_600)
        )
        XCTAssertNil(
            UnixTimeParser.detectFormat(input: "", start: 946_684_800, end: 32_503_593_600)
        )
    }

    // MARK: - 相对时间

    func testRelativeStringPastUnits() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-30), to: now), "30 秒前")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-90), to: now), "1 分钟前")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-7_200), to: now), "2 小时前")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-259_200), to: now), "3 天前")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-5_184_000), to: now), "2 个月前")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-63_072_000), to: now), "2 年前")
    }

    func testRelativeStringFuture() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(120), to: now), "2 分钟后")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now, to: now), "现在")
    }

    // MARK: - 结果与格式化

    func testMakeResultUTCAndUnixSeconds() {
        let date = Date(timeIntervalSince1970: 1_709_208_000) // 2024-02-29T12:00:00Z
        let result = UnixTimeParser.makeResult(date: date)
        XCTAssertEqual(result.utc, "2024-02-29T12:00:00Z")
        XCTAssertEqual(result.unixSeconds, 1_709_208_000)
        XCTAssertTrue(result.isLeapYear)
        XCTAssertEqual(result.dayOfYear, 60)
        XCTAssertEqual(result.otherFormats.count, UnixTimeParser.otherFormatStrings.count)
        XCTAssertEqual(result.otherFormats.count, 6)
    }

    func testMakeResultNonLeapYear() {
        let date = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14
        let result = UnixTimeParser.makeResult(date: date)
        XCTAssertFalse(result.isLeapYear)
        XCTAssertEqual(result.unixSeconds, 1_700_000_000)
    }

    func testFormatInFixedTimeZone() {
        let date = Date(timeIntervalSince1970: 0)
        let shanghai = TimeZone(secondsFromGMT: 8 * 3600)!
        let text = UnixTimeParser.format(date: date, in: shanghai)
        XCTAssertTrue(text.hasPrefix("1970-01-01 08:00:00 "), "实际输出：\(text)")
    }

    func testOtherFormatStringsAreValidPatterns() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        for format in UnixTimeParser.otherFormatStrings {
            let formatter = DateFormatter()
            formatter.dateFormat = format
            let output = formatter.string(from: date)
            XCTAssertFalse(output.isEmpty, "格式 \(format) 输出为空")
        }
    }

    func testOutOfRangeSecondsAreInvalid() {
        for input in ["99999999999999999999", "9223372036854775807", "-9223372036854775809", "1e300", "0x1p80", "16000000000000"] {
            XCTAssertNil(UnixTimeParser.parse(input: input, format: .seconds), input)
        }
        // 318857-05-20T17:46:40Z 仍在日历可表示范围内
        let far = UnixTimeParser.parse(input: "10000000000000", format: .seconds)
        XCTAssertEqual(far.map { UnixTimeParser.makeResult(date: $0).utc }, "318857-05-20T17:46:40Z")
    }

    func testOutOfRangeMillisecondsAreInvalid() {
        for input in ["9223372036854775807", "9223372036854775808", "-9223372036854775808", "1e300"] {
            XCTAssertNil(UnixTimeParser.parse(input: input, format: .milliseconds), input)
        }
        XCTAssertEqual(
            UnixTimeParser.parse(input: "8640000000000000", format: .milliseconds),
            Date(timeIntervalSince1970: 8_640_000_000_000)
        )
    }

    func testExpressionOverflowDoesNotWrap() {
        XCTAssertEqual(UnixTimeParser.numericValue("9223372036854775807+1"), 9_223_372_036_854_775_808)
        XCTAssertEqual(UnixTimeParser.numericValue("4611686018427387904*2"), 9_223_372_036_854_775_808)
    }

    func testExpressionPrecedenceAndIntegerDivision() {
        // 期望值由 python3 按整数除法（向零截断）算出
        let cases: [(String, Double)] = [
            ("2+3*4", 14), ("2*3+4*5", 26), ("2-3*4", -10), ("1-2-3", -4), ("8/4/2", 1),
            ("7/2*2", 6), ("1-7/2", -2), ("08+1", 9), ("010", 10), ("1700000000-3600*24*7", 1_699_395_200),
        ]
        for (text, expected) in cases {
            XCTAssertEqual(UnixTimeParser.numericValue(text), expected, text)
        }
        for text in ["5/0+1", "5/00", "0/0", "1+", "+1+1", "1++1", "1.5+1", "1 + 1"] {
            XCTAssertNil(UnixTimeParser.numericValue(text), text)
        }
    }

    func testVeryLongExpressionDoesNotOverflowStack() {
        let text = Array(repeating: "1", count: 20_000).joined(separator: "+")
        XCTAssertEqual(UnixTimeParser.numericValue(text), 20_000)
    }

    func testFractionalSecondsBeforeEpochRoundDown() {
        // -0.5 秒是 1969-12-31T23:59:59.5Z，整秒为 -1，与 UTC 一栏一致
        let half = UnixTimeParser.makeResult(date: Date(timeIntervalSince1970: -0.5))
        XCTAssertEqual(half.utc, "1969-12-31T23:59:59Z")
        XCTAssertEqual(half.unixSeconds, -1)
        XCTAssertEqual(UnixTimeParser.makeResult(date: Date(timeIntervalSince1970: 1.9)).unixSeconds, 1)
        XCTAssertEqual(UnixTimeParser.makeResult(date: Date(timeIntervalSince1970: -2)).unixSeconds, -2)
    }

    func testISO8601RejectsNonexistentDays() {
        for text in [
            "2023-02-29T00:00:00Z", "2100-02-29T00:00:00Z", "2024-02-30T00:00:00.5Z",
            "2024-04-31T00:00:00+08:00", "2024-13-01T00:00:00Z",
        ] {
            XCTAssertNil(UnixTimeParser.parse(input: text, format: .iso8601), text)
            XCTAssertNil(UnixTimeParser.detectFormat(input: text, start: 946_684_800, end: 32_503_593_600), text)
        }
        XCTAssertEqual(
            UnixTimeParser.parse(input: "2000-02-29T23:59:59-08:00", format: .iso8601),
            Date(timeIntervalSince1970: 951_897_599)
        )
        XCTAssertNotNil(UnixTimeParser.parse(input: "2024-12-31T00:00:00Z", format: .iso8601))
    }

    func testISO8601WithoutTimeOrZoneUsesGivenTimeZone() {
        let shanghai = TimeZone(identifier: "Asia/Shanghai")!
        // 期望值由 python3 datetime + zoneinfo 算出
        let cases: [(String, Double)] = [
            ("2024-02-29", 1_709_136_000), ("2024-02-29 12:00", 1_709_179_200),
            ("2024-02-29T12:00:30", 1_709_179_230), ("2024-02-29 12:00:00+0530", 1_709_188_200),
            ("2024-02-29T12:00:00-08", 1_709_236_800), ("2024-02-29t12:00:00z", 1_709_208_000),
        ]
        for (text, expected) in cases {
            XCTAssertEqual(UnixTimeParser.parseISO(text, timeZone: shanghai)?.timeIntervalSince1970, expected, text)
        }
        // 纽约 2024-03-10 02:00 起为夏令时
        let newYork = TimeZone(identifier: "America/New_York")!
        XCTAssertEqual(UnixTimeParser.parseISO("2024-03-10 01:59:59", timeZone: newYork)?.timeIntervalSince1970, 1_710_053_999)
        XCTAssertEqual(UnixTimeParser.parseISO("2024-03-10 03:00:00", timeZone: newYork)?.timeIntervalSince1970, 1_710_054_000)
        for text in ["2024-2-9", "2024-02-29T", "2024-02-29T24:00:00Z", "2024-02-29T12", "2024-02-29T12:60:00Z", "2024-02-29Z"] {
            XCTAssertNil(UnixTimeParser.parseISO(text), text)
        }
    }

    func testDetectFormatPrefersDateOverSubtraction() {
        XCTAssertEqual(UnixTimeParser.detectFormat(input: "2024-01-15", start: 946_684_800, end: 32_503_593_600), .iso8601)
        XCTAssertEqual(UnixTimeParser.detectFormat(input: "1700000000-3600", start: 946_684_800, end: 32_503_593_600), .seconds)
    }

    func testDatesBefore1582FollowISO8601() {
        // Go 与 .NET 的零值时间
        let zero = UnixTimeParser.makeResult(date: Date(timeIntervalSince1970: -62_135_596_800), timeZone: .gmt)
        XCTAssertEqual(zero.utc, "0001-01-01T00:00:00Z")
        XCTAssertEqual(zero.dayOfYear, 1)
        XCTAssertEqual(zero.otherFormats[2], "0001-01-01")
        XCTAssertEqual(UnixTimeParser.parseISO("0001-01-01T00:00:00Z")?.timeIntervalSince1970, -62_135_596_800)
        XCTAssertEqual(UnixTimeParser.parseISO("1582-10-14T00:00:00Z")?.timeIntervalSince1970, -12_219_379_200)
        XCTAssertNil(UnixTimeParser.parseISO("1500-02-29T00:00:00Z"))
    }

    func testLocalTimeAndISOWeek() {
        let shanghai = TimeZone(identifier: "Asia/Shanghai")!
        // 期望周序由 python3 date.isocalendar() 算出
        for (text, week, day) in [
            ("1970-01-01", 1, 1), ("2021-01-03", 53, 3), ("2024-12-30", 1, 365), ("2020-12-31", 53, 366), ("2023-01-01", 52, 1),
        ] {
            let result = UnixTimeParser.makeResult(
                date: UnixTimeParser.parseISO(text, timeZone: shanghai)!, timeZone: shanghai
            )
            XCTAssertEqual(result.local, "\(text)T00:00:00+08:00")
            XCTAssertEqual(result.weekOfYear, week, text)
            XCTAssertEqual(result.dayOfYear, day, text)
        }
        let early = UnixTimeParser.makeResult(date: Date(timeIntervalSince1970: -2_300_000_000), timeZone: shanghai)
        XCTAssertEqual(early.local, "1897-02-11T23:12:23+08:05:43")
    }

    func testCivilDateMatchesCalendarSince1583() {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        for days in stride(from: -141_000, through: 1_000_000, by: 97) {
            let civil = CivilDate(daysSinceEpoch: days)
            let date = Date(timeIntervalSince1970: Double(days) * 86_400)
            let expected = calendar.dateComponents([.year, .month, .day, .weekOfYear], from: date)
            XCTAssertEqual([civil.year, civil.month, civil.day, civil.isoWeek],
                           [expected.year!, expected.month!, expected.day!, expected.weekOfYear!])
            XCTAssertEqual(CivilDate(year: civil.year, month: civil.month, day: civil.day), civil)
        }
    }
}
