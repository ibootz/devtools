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
}
