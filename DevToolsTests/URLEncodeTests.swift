import XCTest
@testable import DevTools

final class URLEncodeTests: XCTestCase {

    func testEncodeRFC3986Strict() {
        XCTAssertEqual(URLEncodeLogic.encode("a b&c=1"), "a%20b%26c%3D1")
        XCTAssertEqual(URLEncodeLogic.encode("AZaz09-._~"), "AZaz09-._~")
        XCTAssertEqual(URLEncodeLogic.encode("https://example.com/a?b=c&d=e"), "https%3A%2F%2Fexample.com%2Fa%3Fb%3Dc%26d%3De")
        XCTAssertEqual(URLEncodeLogic.encode("中文"), "%E4%B8%AD%E6%96%87")
        XCTAssertEqual(URLEncodeLogic.encode("!*'()"), "%21%2A%27%28%29")
        XCTAssertEqual(URLEncodeLogic.encode("+"), "%2B")
        XCTAssertEqual(URLEncodeLogic.encode(""), "")
        XCTAssertEqual(URLEncodeLogic.encode("😀"), "%F0%9F%98%80")
    }

    func testEncodeFormMode() {
        XCTAssertEqual(URLEncodeLogic.encode("a b&c=1", mode: .form), "a+b%26c%3D1")
        XCTAssertEqual(URLEncodeLogic.encode("hello world", mode: .form), "hello+world")
        XCTAssertEqual(URLEncodeLogic.encode("AZaz09-._~*", mode: .form), "AZaz09-._%7E*")
        XCTAssertEqual(URLEncodeLogic.encode("!*'()", mode: .form), "%21*%27%28%29")
        XCTAssertEqual(URLEncodeLogic.encode("中文 空格", mode: .form), "%E4%B8%AD%E6%96%87+%E7%A9%BA%E6%A0%BC")
        XCTAssertEqual(URLEncodeLogic.encode("", mode: .form), "")
    }

    func testDecodeModes() throws {
        XCTAssertEqual(try URLEncodeLogic.decode("a%20b%26c%3D1"), "a b&c=1")
        XCTAssertEqual(try URLEncodeLogic.decode("%E4%B8%AD%E6%96%87"), "中文")
        XCTAssertEqual(try URLEncodeLogic.decode("%e4%b8%ad"), "中")
        XCTAssertEqual(try URLEncodeLogic.decode("abc%2fdef"), "abc/def")
        // RFC 3986 模式不把 + 当空格
        XCTAssertEqual(try URLEncodeLogic.decode("a+b"), "a+b")
        XCTAssertEqual(try URLEncodeLogic.decode(""), "")
        XCTAssertEqual(try URLEncodeLogic.decode("plain text"), "plain text")

        // 表单模式把 + 还原为空格
        XCTAssertEqual(try URLEncodeLogic.decode("a+b%26c%3D1", mode: .form), "a b&c=1")
        XCTAssertEqual(try URLEncodeLogic.decode("hello+world", mode: .form), "hello world")
        XCTAssertEqual(try URLEncodeLogic.decode("%E4%B8%AD%E6%96%87+ok", mode: .form), "中文 ok")
    }

    func testDecodeThrowsOnInvalidPercent() {
        XCTAssertThrowsError(try URLEncodeLogic.decode("abc%2")) { error in
            XCTAssertEqual(error as? URLEncodeError, .invalidPercentEncoding(offset: 3))
        }
        XCTAssertThrowsError(try URLEncodeLogic.decode("%")) { error in
            XCTAssertEqual(error as? URLEncodeError, .invalidPercentEncoding(offset: 0))
        }
        XCTAssertThrowsError(try URLEncodeLogic.decode("100%")) { error in
            XCTAssertEqual(error as? URLEncodeError, .invalidPercentEncoding(offset: 3))
        }
        XCTAssertThrowsError(try URLEncodeLogic.decode("%2G")) { error in
            XCTAssertEqual(error as? URLEncodeError, .invalidPercentEncoding(offset: 0))
        }
        XCTAssertThrowsError(try URLEncodeLogic.decode("ok%zzok")) { error in
            XCTAssertEqual(error as? URLEncodeError, .invalidPercentEncoding(offset: 2))
        }
        // 解码出的字节不是合法 UTF-8
        XCTAssertThrowsError(try URLEncodeLogic.decode("%FF")) { error in
            XCTAssertEqual(error as? URLEncodeError, .invalidUTF8)
        }
        XCTAssertThrowsError(try URLEncodeLogic.decode("%E4%B8")) { error in
            XCTAssertEqual(error as? URLEncodeError, .invalidUTF8)
        }
        XCTAssertNotNil(URLEncodeError.invalidPercentEncoding(offset: 0).errorDescription)
    }

    func testRoundTrip() throws {
        let samples = ["", "hello world", "a+b", "中文 😀", "x=1&y=2/3?z=4#5", "~._-*!'()"]
        for mode in URLEncodeMode.allCases {
            for sample in samples {
                let encoded = URLEncodeLogic.encode(sample, mode: mode)
                XCTAssertEqual(try URLEncodeLogic.decode(encoded, mode: mode), sample)
            }
        }
    }

    func testDecodeKeepsLeadingByteOrderMark() throws {
        // node: decodeURIComponent('%EF%BB%BFA') 的首个码点是 U+FEFF
        for mode in URLEncodeMode.allCases {
            let decoded = try URLEncodeLogic.decode("%EF%BB%BFA", mode: mode)
            XCTAssertEqual(Array(decoded.unicodeScalars.map(\.value)), [0xFEFF, 0x41])
            XCTAssertEqual(URLEncodeLogic.encode(decoded, mode: mode), "%EF%BB%BFA")
        }
    }
}
