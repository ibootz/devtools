import XCTest
@testable import DevTools

final class BackslashEscapeTests: XCTestCase {

    func testEscapeBasicSequences() {
        XCTAssertEqual(
            BackslashEscapeLogic.escape("Hello\nWorld\t\"quoted\" \\ /"),
            "Hello\\nWorld\\t\\\"quoted\\\" \\\\ /"
        )
        XCTAssertEqual(BackslashEscapeLogic.escape("\r"), "\\r")
        XCTAssertEqual(BackslashEscapeLogic.escape("\u{08}\u{0C}"), "\\b\\f")
        XCTAssertEqual(BackslashEscapeLogic.escape("\u{01}"), "\\u0001")
        XCTAssertEqual(BackslashEscapeLogic.escape("plain text"), "plain text")
        XCTAssertEqual(BackslashEscapeLogic.escape(""), "")
    }

    func testEscapeOptions() {
        XCTAssertEqual(
            BackslashEscapeLogic.escape("a/b", options: BackslashEscapeOptions(escapeSlash: true)),
            "a\\/b"
        )
        XCTAssertEqual(BackslashEscapeLogic.escape("a/b"), "a/b")

        // 默认为空保留非 ASCII
        XCTAssertEqual(BackslashEscapeLogic.escape("中文 😀"), "中文 😀")
        XCTAssertEqual(
            BackslashEscapeLogic.escape("中", options: BackslashEscapeOptions(escapeUnicodeNonASCII: true)),
            "\\u4e2d"
        )
        XCTAssertEqual(
            BackslashEscapeLogic.escape("😀", options: BackslashEscapeOptions(escapeUnicodeNonASCII: true)),
            "\\ud83d\\ude00"
        )
        XCTAssertEqual(
            BackslashEscapeLogic.escape("a\n中", options: BackslashEscapeOptions(escapeUnicodeNonASCII: true)),
            "a\\n\\u4e2d"
        )
    }

    func testUnescapeBasicSequences() throws {
        XCTAssertEqual(
            try BackslashEscapeLogic.unescape("a\\nb\\tc\\rd\\\\e\\\"f\\/g"),
            "a\nb\tc\rd\\e\"f/g"
        )
        XCTAssertEqual(try BackslashEscapeLogic.unescape("\\b\\f"), "\u{08}\u{0C}")
        XCTAssertEqual(try BackslashEscapeLogic.unescape("plain text"), "plain text")
        XCTAssertEqual(try BackslashEscapeLogic.unescape(""), "")
    }

    func testUnescapeUnicodeAndSurrogatePairs() throws {
        XCTAssertEqual(try BackslashEscapeLogic.unescape("\\u4e2d\\u6587"), "中文")
        XCTAssertEqual(try BackslashEscapeLogic.unescape("\\u4E2D"), "中")
        XCTAssertEqual(try BackslashEscapeLogic.unescape("\\ud83d\\ude00"), "😀")
        XCTAssertEqual(try BackslashEscapeLogic.unescape("a\\u0041b"), "aAb")
    }

    func testUnescapeErrors() {
        XCTAssertThrowsError(try BackslashEscapeLogic.unescape("abc\\")) { error in
            XCTAssertEqual(error as? BackslashEscapeError, .danglingBackslash(offset: 3))
        }
        XCTAssertThrowsError(try BackslashEscapeLogic.unescape("\\q")) { error in
            XCTAssertEqual(error as? BackslashEscapeError, .invalidEscapeSequence(sequence: "q", offset: 0))
        }
        XCTAssertThrowsError(try BackslashEscapeLogic.unescape("ok\\x")) { error in
            XCTAssertEqual(error as? BackslashEscapeError, .invalidEscapeSequence(sequence: "x", offset: 2))
        }
        XCTAssertThrowsError(try BackslashEscapeLogic.unescape("\\u12")) { error in
            XCTAssertEqual(error as? BackslashEscapeError, .invalidUnicodeEscape(sequence: "12", offset: 0))
        }
        XCTAssertThrowsError(try BackslashEscapeLogic.unescape("\\uZZZZ")) { error in
            XCTAssertEqual(error as? BackslashEscapeError, .invalidUnicodeEscape(sequence: "ZZZZ", offset: 0))
        }
        XCTAssertThrowsError(try BackslashEscapeLogic.unescape("\\uD83D")) { error in
            XCTAssertEqual(error as? BackslashEscapeError, .invalidUnicodeEscape(sequence: "D83D", offset: 0))
        }
        XCTAssertThrowsError(try BackslashEscapeLogic.unescape("\\uDC00")) { error in
            XCTAssertEqual(error as? BackslashEscapeError, .invalidUnicodeEscape(sequence: "DC00", offset: 0))
        }
        XCTAssertThrowsError(try BackslashEscapeLogic.unescape("\\uD83D\\u0041"))
        XCTAssertNotNil(BackslashEscapeError.danglingBackslash(offset: 0).errorDescription)
    }

    func testRoundTrip() throws {
        let samples = [
            "",
            "plain text",
            "a\nb\tc\rd\\e\"f/g",
            "中文 😀 mixed with \"quotes\" and \\slashes\\",
            "control: \u{01}\u{08}\u{0C}",
        ]
        for escapeSlash in [false, true] {
            for unicode in [false, true] {
                let options = BackslashEscapeOptions(
                    escapeSlash: escapeSlash,
                    escapeUnicodeNonASCII: unicode
                )
                for sample in samples {
                    let escaped = BackslashEscapeLogic.escape(sample, options: options)
                    XCTAssertEqual(try BackslashEscapeLogic.unescape(escaped), sample)
                }
            }
        }
    }

    func testEscapeUnicodeBoundaries() {
        // python3: json.dumps("\x1f\x80é\uffff\U00010000\U0010ffff")
        XCTAssertEqual(
            BackslashEscapeLogic.escape(
                "\u{1F}\u{80}é\u{FFFF}\u{10000}\u{10FFFF}",
                options: BackslashEscapeOptions(escapeUnicodeNonASCII: true)
            ),
            "\\u001f\\u0080\\u00e9\\uffff\\ud800\\udc00\\udbff\\udfff"
        )
    }
}
