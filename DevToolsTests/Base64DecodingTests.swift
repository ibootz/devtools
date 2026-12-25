import XCTest
@testable import DevTools

final class Base64DecodingTests: XCTestCase {

    private func assertThrows(
        _ text: String,
        allowsExcessPadding: Bool = false,
        _ expected: Base64DecodingError,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(
            try Base64Decoding.decode(text, allowsExcessPadding: allowsExcessPadding),
            line: line
        ) { error in
            XCTAssertEqual(error as? Base64DecodingError, expected, line: line)
        }
    }

    func testDecodesPaddedUnpaddedAndWhitespace() {
        for text in ["SGVsbG8=", "SGVsbG8", " SGVs\r\nbG8 =\t"] {
            XCTAssertEqual(try Base64Decoding.decode(text), Data("Hello".utf8), text)
        }
        XCTAssertEqual(try Base64Decoding.decode("YQ"), Data("a".utf8))
        XCTAssertEqual(try Base64Decoding.decode("YWJj"), Data("abc".utf8))
    }

    func testDecodesBothAlphabets() {
        let bytes = Data([0xFB, 0xEF, 0xFF])
        XCTAssertEqual(try Base64Decoding.decode("++//"), bytes)
        XCTAssertEqual(try Base64Decoding.decode("--__"), bytes)
    }

    func testEmptyInputReturnsEmptyData() {
        for text in ["", " \n\t "] {
            XCTAssertEqual(try Base64Decoding.decode(text), Data())
            XCTAssertEqual(try Base64Decoding.decode(text, allowsExcessPadding: true), Data())
        }
    }

    func testDistinguishesErrors() {
        assertThrows("SGVsbG8*", .invalidCharacter("*"))
        assertThrows("中文", .invalidCharacter("中"))
        assertThrows("a", .invalidLength)
        assertThrows("abcde", .invalidLength)
        assertThrows("YQ=", .invalidPadding)
        assertThrows("YWJj=", .invalidPadding)
        assertThrows("SGVsbG8===", .invalidPadding)
        assertThrows("SGVsbG8=x", .invalidPadding)
        assertThrows("=", .invalidPadding)
    }

    func testExcessPaddingOption() {
        for text in ["YQ", "YQ=", "YQ==", "YQ===="] {
            XCTAssertEqual(try Base64Decoding.decode(text, allowsExcessPadding: true), Data("a".utf8), text)
        }
        XCTAssertEqual(try Base64Decoding.decode("YWJj=", allowsExcessPadding: true), Data("abc".utf8))

        // 只放宽末尾 `=` 的数量，其余错误照常抛出
        assertThrows("=", allowsExcessPadding: true, .invalidPadding)
        assertThrows("YQ==YQ==", allowsExcessPadding: true, .invalidPadding)
        assertThrows("a===", allowsExcessPadding: true, .invalidLength)
        assertThrows("YQ*=", allowsExcessPadding: true, .invalidCharacter("*"))
    }

    func testUnicodeWhitespaceAndCombiningMarks() {
        // 非 ASCII 空白与 ASCII 空白同样忽略
        for text in ["SGVs\u{00A0}bG8=", "\u{3000}SGVsbG8", "SGVs\u{2028}bG8\u{0085}="] {
            XCTAssertEqual(try Base64Decoding.decode(text), Data("Hello".utf8), text.debugDescription)
        }
        // 带组合附加符的字母、等号不是 Base64 字符，错误里带完整的字素簇
        assertThrows("SGVsbG8\u{0301}", .invalidCharacter("8\u{0301}"))
        assertThrows("YWJjZA=\u{0301}=", .invalidCharacter("=\u{0301}"))
    }
}
