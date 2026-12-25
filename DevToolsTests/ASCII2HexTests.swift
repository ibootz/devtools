import XCTest
@testable import DevTools

final class ASCII2HexTests: XCTestCase {

    func testDefaultEncodeUsesSpaceAndUppercase() {
        XCTAssertEqual(ASCII2HexLogic.encode("Hello"), "48 65 6C 6C 6F")
        XCTAssertEqual(ASCII2HexLogic.encode("AB"), "41 42")
        XCTAssertEqual(ASCII2HexLogic.encode("a"), "61")
        XCTAssertEqual(ASCII2HexOptions(), ASCII2HexOptions(separator: .space, letterCase: .uppercase))
    }

    func testSeparatorOptions() {
        XCTAssertEqual(ASCII2HexLogic.encode("Hello", separator: .none), "48656C6C6F")
        XCTAssertEqual(ASCII2HexLogic.encode("Hello", separator: .space), "48 65 6C 6C 6F")
        XCTAssertEqual(ASCII2HexLogic.encode("Hello", separator: .comma), "48,65,6C,6C,6F")
        XCTAssertEqual(ASCII2HexLogic.encode("Hello", separator: .dash), "48-65-6C-6C-6F")
        XCTAssertEqual(ASCII2HexSeparator.none.value, "")
        XCTAssertEqual(ASCII2HexSeparator.space.value, " ")
        XCTAssertEqual(ASCII2HexSeparator.comma.value, ",")
        XCTAssertEqual(ASCII2HexSeparator.dash.value, "-")
    }

    func testCaseOptions() {
        let lower = ASCII2HexOptions(separator: .space, letterCase: .lowercase)
        XCTAssertEqual(ASCII2HexLogic.encode("Hello", options: lower), "48 65 6c 6c 6f")
        XCTAssertEqual(ASCII2HexLogic.encode("Hello", separator: .none, uppercase: false), "48656c6c6f")
        XCTAssertEqual(ASCII2HexLogic.encode("FF", separator: .comma, uppercase: false), "46,46")
        XCTAssertEqual(ASCII2HexLogic.encode("ff", separator: .dash, uppercase: true), "66-66")
    }

    func testUTF8Bytes() {
        XCTAssertEqual(ASCII2HexLogic.encode("中"), "E4 B8 AD")
        XCTAssertEqual(ASCII2HexLogic.encode("中", separator: .dash), "E4-B8-AD")
        XCTAssertEqual(ASCII2HexLogic.encode("😀", separator: .none), "F09F9880")
        XCTAssertEqual(ASCII2HexLogic.encode("a\nb"), "61 0A 62")
    }

    func testEmptyInput() {
        XCTAssertEqual(ASCII2HexLogic.encode(""), "")
        XCTAssertEqual(ASCII2HexLogic.encode("", separator: .dash), "")
        XCTAssertEqual(ASCII2HexLogic.encode("", options: ASCII2HexOptions(separator: .comma, letterCase: .lowercase)), "")
    }

    func testRoundTripThroughHex2ASCII() throws {
        let samples = ["Hello", "a\nb\tc", "中文 😀", "0123456789 abc XYZ"]
        for sample in samples {
            for separator in [ASCII2HexSeparator.none, .space, .comma] {
                let hex = ASCII2HexLogic.encode(sample, separator: separator)
                XCTAssertEqual(try Hex2ASCIILogic.decode(hex), sample)
            }
        }
    }
}
