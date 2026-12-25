import XCTest
@testable import DevTools

final class StringInspectTests: XCTestCase {

    func testStatsASCII() {
        let stats = StringInspectLogic.stats(of: "Hello, world! This is Swift.")
        XCTAssertEqual(stats.characterCount, 28)
        XCTAssertEqual(stats.utf8ByteCount, 28)
        XCTAssertEqual(stats.utf16CodeUnitCount, 28)
        XCTAssertEqual(stats.unicodeScalarCount, 28)
        XCTAssertEqual(stats.wordCount, 5)
        XCTAssertEqual(stats.lineCount, 1)
        XCTAssertEqual(stats.sentenceCount, 2)
    }

    func testStatsUnicodeAndCombiningMarks() {
        let stats = StringInspectLogic.stats(of: "你好🙂")
        XCTAssertEqual(stats.characterCount, 3)
        XCTAssertEqual(stats.utf8ByteCount, 10)
        XCTAssertEqual(stats.utf16CodeUnitCount, 4)
        XCTAssertEqual(stats.unicodeScalarCount, 3)

        let combining = StringInspectLogic.stats(of: "e\u{301}")
        XCTAssertEqual(combining.characterCount, 1)
        XCTAssertEqual(combining.utf8ByteCount, 3)
        XCTAssertEqual(combining.utf16CodeUnitCount, 2)
        XCTAssertEqual(combining.unicodeScalarCount, 2)
    }

    func testLineAndSentenceCounts() {
        XCTAssertEqual(StringInspectLogic.lineCount(of: ""), 0)
        XCTAssertEqual(StringInspectLogic.lineCount(of: "a"), 1)
        XCTAssertEqual(StringInspectLogic.lineCount(of: "a\nb"), 2)
        XCTAssertEqual(StringInspectLogic.lineCount(of: "a\n"), 2)
        XCTAssertEqual(StringInspectLogic.lineCount(of: "a\r\nb\nc"), 3)

        XCTAssertEqual(StringInspectLogic.sentenceCount(of: ""), 0)
        XCTAssertEqual(StringInspectLogic.sentenceCount(of: "   "), 0)
        XCTAssertEqual(StringInspectLogic.sentenceCount(of: "Hello"), 1)
        XCTAssertEqual(StringInspectLogic.sentenceCount(of: "Hello. World!"), 2)
        XCTAssertEqual(StringInspectLogic.sentenceCount(of: "Hello... World?"), 2)
        XCTAssertEqual(StringInspectLogic.sentenceCount(of: "你好。世界！"), 2)
        XCTAssertEqual(StringInspectLogic.sentenceCount(of: "Hello, world! How are you? 你好🙂"), 3)

        XCTAssertEqual(StringInspectLogic.wordCount(of: "Hello, world! This is Swift."), 5)
        XCTAssertEqual(StringInspectLogic.wordCount(of: "a1 b2"), 2)
        XCTAssertEqual(StringInspectLogic.wordCount(of: ""), 0)
    }

    func testCodePoints() {
        let points = StringInspectLogic.codePoints(of: "A你🙂")
        XCTAssertEqual(points.count, 3)

        XCTAssertEqual(points[0].index, 0)
        XCTAssertEqual(points[0].scalarValue, 0x41)
        XCTAssertEqual(points[0].unicode, "U+0041")
        XCTAssertEqual(points[0].character, "A")
        XCTAssertEqual(points[0].utf8Hex, "41")

        XCTAssertEqual(points[1].index, 1)
        XCTAssertEqual(points[1].scalarValue, 0x4F60)
        XCTAssertEqual(points[1].unicode, "U+4F60")
        XCTAssertEqual(points[1].character, "你")
        XCTAssertEqual(points[1].utf8Hex, "E4 BD A0")

        XCTAssertEqual(points[2].index, 2)
        XCTAssertEqual(points[2].scalarValue, 0x1F642)
        XCTAssertEqual(points[2].unicode, "U+1F642")
        XCTAssertEqual(points[2].character, "🙂")
        XCTAssertEqual(points[2].utf8Hex, "F0 9F 99 82")

        let newline = StringInspectLogic.codePoints(of: "a\n")
        XCTAssertEqual(newline.count, 2)
        XCTAssertEqual(newline[1].unicode, "U+000A")
        XCTAssertEqual(newline[1].utf8Hex, "0A")
        XCTAssertEqual(StringInspectLogic.codePoints(of: ""), [])
    }

    func testReverseAndCaseConversion() {
        XCTAssertEqual(StringInspectLogic.reverse("abc"), "cba")
        XCTAssertEqual(StringInspectLogic.reverse("你好世界"), "界世好你")
        XCTAssertEqual(StringInspectLogic.reverse("e\u{301}abc"), "cbae\u{301}")
        XCTAssertEqual(StringInspectLogic.reverse(""), "")
        XCTAssertEqual(StringInspectLogic.toUpperCase("Hello Swift"), "HELLO SWIFT")
        XCTAssertEqual(StringInspectLogic.toLowerCase("Hello Swift"), "hello swift")
    }

    func testURLEncodingAndDecoding() throws {
        XCTAssertEqual(
            try StringInspectLogic.urlEncode("hello world/你好?"),
            "hello%20world%2F%E4%BD%A0%E5%A5%BD%3F"
        )
        XCTAssertEqual(try StringInspectLogic.urlEncode("a-b_c.d~e"), "a-b_c.d~e")
        XCTAssertEqual(try StringInspectLogic.urlEncode(""), "")
        XCTAssertEqual(
            try StringInspectLogic.urlDecode("hello%20world%2F%E4%BD%A0%E5%A5%BD%3F"),
            "hello world/你好?"
        )
        XCTAssertEqual(try StringInspectLogic.urlDecode("hello"), "hello")
        XCTAssertThrowsError(try StringInspectLogic.urlDecode("%ZZ")) { error in
            XCTAssertEqual(error as? StringInspectError, .encodingFailed)
        }
    }

    func testBase64EncodingAndDecoding() throws {
        XCTAssertEqual(StringInspectLogic.base64Encode("hello"), "aGVsbG8=")
        XCTAssertEqual(StringInspectLogic.base64Encode("你好"), "5L2g5aW9")
        XCTAssertEqual(StringInspectLogic.base64Encode(""), "")
        XCTAssertEqual(try StringInspectLogic.base64Decode("aGVsbG8="), "hello")
        XCTAssertEqual(try StringInspectLogic.base64Decode("5L2g5aW9"), "你好")
        XCTAssertEqual(try StringInspectLogic.base64Decode("aGVs bG8=\n"), "hello")
        XCTAssertEqual(try StringInspectLogic.base64Decode(""), "")
        // 缺失或多余的填充都能解
        XCTAssertEqual(try StringInspectLogic.base64Decode("aGVsbG8"), "hello")
        XCTAssertEqual(try StringInspectLogic.base64Decode("aGVsbG8=="), "hello")

        XCTAssertThrowsError(try StringInspectLogic.base64Decode("!!!")) { error in
            XCTAssertEqual(error as? StringInspectError, .invalidBase64)
        }
        XCTAssertThrowsError(try StringInspectLogic.base64Decode("/w==")) { error in
            XCTAssertEqual(error as? StringInspectError, .invalidUTF8)
        }
    }

    func testTransformationsSummary() throws {
        let summary = try StringInspectLogic.transformations(of: "abc")
        XCTAssertEqual(
            summary,
            StringTransformations(
                reversed: "cba",
                uppercased: "ABC",
                lowercased: "abc",
                urlEncoded: "abc",
                base64: "YWJj"
            )
        )

        let unicode = try StringInspectLogic.transformations(of: "你好")
        XCTAssertEqual(unicode.reversed, "好你")
        XCTAssertEqual(try StringInspectLogic.urlDecode(unicode.urlEncoded), "你好")
        XCTAssertEqual(try StringInspectLogic.base64Decode(unicode.base64), "你好")
    }

    func testBase64DecodeKeepsLeadingByteOrderMark() throws {
        XCTAssertEqual(Array(try StringInspectLogic.base64Decode("77u/QUI=").utf8), [0xEF, 0xBB, 0xBF, 0x41, 0x42])
    }
}
