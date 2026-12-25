import XCTest
@testable import DevTools

final class Hex2ASCIITests: XCTestCase {

    func testDecodeBasicFormats() throws {
        XCTAssertEqual(try Hex2ASCIILogic.decode("48 65 6C 6C 6F"), "Hello")
        XCTAssertEqual(try Hex2ASCIILogic.decode("48656c6c6f"), "Hello")
        XCTAssertEqual(try Hex2ASCIILogic.decode("48,65,6C,6C,6F"), "Hello")
        XCTAssertEqual(try Hex2ASCIILogic.decode("0x48 0x65 0x6C 0x6C 0x6F"), "Hello")
        XCTAssertEqual(try Hex2ASCIILogic.decode("0X48 0X65 0X6C 0X6C 0X6F"), "Hello")
        XCTAssertEqual(try Hex2ASCIILogic.decode("48, 0x65\n6C\t6C\r\n6F"), "Hello")
    }

    func testDecodeControlAndUnicode() throws {
        XCTAssertEqual(try Hex2ASCIILogic.decode("0A"), "\n")
        XCTAssertEqual(try Hex2ASCIILogic.decode("00 41"), "\u{00}A")
        XCTAssertEqual(try Hex2ASCIILogic.decode("E4 B8 AD"), "中")
        XCTAssertEqual(try Hex2ASCIILogic.decode("E4B8AD"), "中")
        XCTAssertEqual(try Hex2ASCIILogic.decode("F0 9F 98 80"), "😀")
        // 非合法 UTF-8 字节按 Latin-1 逐个映射
        XCTAssertEqual(try Hex2ASCIILogic.decode("80 FF"), "\u{80}\u{FF}")
        XCTAssertEqual(try Hex2ASCIILogic.decode("41 42 43"), "ABC")
    }

    func testDecodeErrors() {
        XCTAssertThrowsError(try Hex2ASCIILogic.decode("4")) { error in
            XCTAssertEqual(error as? Hex2ASCIIError, .oddLength(1))
        }
        XCTAssertThrowsError(try Hex2ASCIILogic.decode("4 1 2")) { error in
            XCTAssertEqual(error as? Hex2ASCIIError, .oddLength(3))
        }
        XCTAssertThrowsError(try Hex2ASCIILogic.decode("4G")) { error in
            XCTAssertEqual(error as? Hex2ASCIIError, .invalidCharacter("G", offset: 1))
        }
        XCTAssertThrowsError(try Hex2ASCIILogic.decode("41 ZZ")) { error in
            XCTAssertEqual(error as? Hex2ASCIIError, .invalidCharacter("Z", offset: 3))
        }
        XCTAssertThrowsError(try Hex2ASCIILogic.decode("0x4G")) { error in
            XCTAssertEqual(error as? Hex2ASCIIError, .invalidCharacter("G", offset: 3))
        }
        XCTAssertThrowsError(try Hex2ASCIILogic.decode("-")) { error in
            XCTAssertEqual(error as? Hex2ASCIIError, .invalidCharacter("-", offset: 0))
        }
        XCTAssertNotNil(Hex2ASCIIError.oddLength(1).errorDescription)
    }

    func testDecodeEmptyInput() throws {
        XCTAssertEqual(try Hex2ASCIILogic.decode(""), "")
        XCTAssertEqual(try Hex2ASCIILogic.decode("  \n\t, "), "")
        XCTAssertEqual(try Hex2ASCIILogic.decode("0x"), "")
        XCTAssertEqual(try Hex2ASCIILogic.parseHexBytes("0x41 42"), [0x41, 0x42])
    }

    func testRoundTripWithASCII2Hex() throws {
        let samples = [
            "Hello, World!",
            "line1\nline2\t!",
            "中文 😀 mixed",
            "",
        ]
        for separator in [ASCII2HexSeparator.none, .space, .comma] {
            for sample in samples {
                let hex = ASCII2HexLogic.encode(sample, separator: separator)
                XCTAssertEqual(try Hex2ASCIILogic.decode(hex), sample)
            }
        }
    }

    func testDecodeKeepsLeadingByteOrderMark() throws {
        XCTAssertEqual(Array(try Hex2ASCIILogic.decode("EF BB BF 41").utf8), [0xEF, 0xBB, 0xBF, 0x41])
        XCTAssertEqual(Array(try Hex2ASCIILogic.decode("EFBBBF").utf8), [0xEF, 0xBB, 0xBF])
    }
}
