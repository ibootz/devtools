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
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-30), to: now), "30 sec ago")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-90), to: now), "1 min ago")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-7_200), to: now), "2 hr ago")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-259_200), to: now), "3 d ago")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-5_184_000), to: now), "2 mo ago")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(-63_072_000), to: now), "2 yr ago")
    }

    func testRelativeStringFuture() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        XCTAssertEqual(UnixTimeParser.relativeString(from: now.addingTimeInterval(120), to: now), "2 min from now")
        XCTAssertEqual(UnixTimeParser.relativeString(from: now, to: now), "0 sec ago")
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
        XCTAssertTrue(text.hasPrefix("08:00:00"), "实际输出：\(text)")
        XCTAssertTrue(text.contains("1970"), "实际输出：\(text)")
        XCTAssertTrue(text.contains("01"), "实际输出：\(text)")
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

    func testLeapYearIgnoresSystemCalendarEra() {
        // 佛历 2567 年即公历 2024 年
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "UTC")!
        let result = UnixTimeParser.makeResult(date: Date(timeIntervalSince1970: 1_709_208_000), calendar: buddhist)
        XCTAssertTrue(result.isLeapYear)
        XCTAssertEqual(result.dayOfYear, 60)
        let y2023 = UnixTimeParser.makeResult(date: Date(timeIntervalSince1970: 1_700_000_000), calendar: buddhist)
        XCTAssertFalse(y2023.isLeapYear)
    }
}
