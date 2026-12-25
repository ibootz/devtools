import CryptoKit
import XCTest
@testable import DevTools

final class NumberBaseTests: XCTestCase {

    func testCommonBaseConversions() throws {
        XCTAssertEqual(try NumberBaseLogic.convert("255", fromBase: 10, toBase: 2), "11111111")
        XCTAssertEqual(try NumberBaseLogic.convert("255", fromBase: 10, toBase: 8), "377")
        XCTAssertEqual(try NumberBaseLogic.convert("255", fromBase: 10, toBase: 16), "ff")
        XCTAssertEqual(try NumberBaseLogic.convert("255", fromBase: 10, toBase: 10), "255")
        XCTAssertEqual(try NumberBaseLogic.convert("11111111", fromBase: 2, toBase: 10), "255")
        XCTAssertEqual(try NumberBaseLogic.convert("377", fromBase: 8, toBase: 10), "255")
        XCTAssertEqual(try NumberBaseLogic.convert("FF", fromBase: 16, toBase: 10), "255")
        XCTAssertEqual(try NumberBaseLogic.convert("0", fromBase: 10, toBase: 2), "0")
    }

    func testRadix36AndCaseInsensitiveInput() throws {
        XCTAssertEqual(try NumberBaseLogic.convert("zz", fromBase: 36, toBase: 10), "1295")
        XCTAssertEqual(try NumberBaseLogic.convert("ZZ", fromBase: 36, toBase: 10), "1295")
        XCTAssertEqual(try NumberBaseLogic.convert("1295", fromBase: 10, toBase: 36), "zz")
        XCTAssertEqual(try NumberBaseLogic.convert("1295", fromBase: 10, toBase: 36, uppercase: true), "ZZ")
        XCTAssertEqual(try NumberBaseLogic.convert("z", fromBase: 36, toBase: 36), "z")
    }

    func testArbitraryPrecisionIntegers() throws {
        let bigDecimal = "123456789012345678901234567890"
        XCTAssertEqual(try NumberBaseLogic.convert(bigDecimal, fromBase: 10, toBase: 16), "18ee90ff6c373e0ee4e3f0ad2")
        XCTAssertEqual(try NumberBaseLogic.convert(bigDecimal, fromBase: 10, toBase: 36), "byw97um9s91dlz68tsi")
        XCTAssertEqual(
            try NumberBaseLogic.convert(bigDecimal, fromBase: 10, toBase: 2),
            "1100011101110100100001111111101101100001101110011111000001110111001001110001111110000101011010010"
        )
        XCTAssertEqual(try NumberBaseLogic.convert(bigDecimal, fromBase: 10, toBase: 8), "143564417755415637016711617605322")
        XCTAssertEqual(
            try NumberBaseLogic.convert("340282366920938463463374607431768211455", fromBase: 10, toBase: 16),
            "ffffffffffffffffffffffffffffffff"
        )
        XCTAssertEqual(
            try NumberBaseLogic.convert("ffffffffffffffffffffffffffffffff", fromBase: 16, toBase: 10),
            "340282366920938463463374607431768211455"
        )
        XCTAssertEqual(try NumberBaseLogic.convert("ffffffffffffffff", fromBase: 16, toBase: 10), "18446744073709551615")
        XCTAssertEqual(try NumberBaseLogic.convert("18446744073709551615", fromBase: 10, toBase: 16), "ffffffffffffffff")
    }

    func testPrefixesUnderscoresAndSign() throws {
        XCTAssertEqual(try NumberBaseLogic.convert("0xff", fromBase: 16, toBase: 10), "255")
        XCTAssertEqual(try NumberBaseLogic.convert("0XFF", fromBase: 16, toBase: 10), "255")
        XCTAssertEqual(try NumberBaseLogic.convert("0b11111111", fromBase: 2, toBase: 16), "ff")
        XCTAssertEqual(try NumberBaseLogic.convert("0o777", fromBase: 8, toBase: 10), "511")
        XCTAssertEqual(try NumberBaseLogic.convert("1_000", fromBase: 10, toBase: 16), "3e8")
        XCTAssertEqual(try NumberBaseLogic.convert("+1_000", fromBase: 10, toBase: 16), "3e8")
        XCTAssertEqual(try NumberBaseLogic.convert("-ff", fromBase: 16, toBase: 2), "-11111111")
        XCTAssertEqual(try NumberBaseLogic.convert("-0", fromBase: 10, toBase: 2), "0")
        XCTAssertEqual(try NumberBaseLogic.convert("-ff", fromBase: 16, toBase: 10, includePrefix: true), "-255")
    }

    func testGroupingAndFormatting() throws {
        XCTAssertEqual(
            try NumberBaseLogic.convert(
                "305419896",
                fromBase: 10,
                toBase: 16,
                uppercase: true,
                groupSize: 4,
                groupSeparator: " ",
                includePrefix: true
            ),
            "0x1234 5678"
        )
        XCTAssertEqual(
            try NumberBaseLogic.convert(
                "255",
                fromBase: 10,
                toBase: 2,
                groupSize: 4,
                groupSeparator: " ",
                includePrefix: true
            ),
            "0b1111 1111"
        )
        XCTAssertEqual(
            try NumberBaseLogic.convert("1234567", fromBase: 10, toBase: 10, groupSize: 3),
            "1 234 567"
        )
        XCTAssertEqual(
            try NumberBaseLogic.convert("1234567", fromBase: 10, toBase: 10, groupSize: 3, groupSeparator: "_"),
            "1_234_567"
        )
        XCTAssertEqual(
            try NumberBaseLogic.convert("255", fromBase: 10, toBase: 16, includePrefix: true),
            "0xff"
        )
        XCTAssertEqual(
            try NumberBaseLogic.convert("255", fromBase: 10, toBase: 16, uppercase: true, includePrefix: true),
            "0xFF"
        )
        XCTAssertEqual(
            try NumberBaseLogic.convert("255", fromBase: 10, toBase: 10, includePrefix: true),
            "255"
        )
        // 分组大小大于位数时不补齐
        XCTAssertEqual(try NumberBaseLogic.convert("255", fromBase: 10, toBase: 16, groupSize: 4), "ff")
    }

    func testConvertAll() throws {
        let results = try NumberBaseLogic.convertAll("255", fromBase: 10)
        XCTAssertEqual(results.map(\.base), [2, 8, 10, 16])
        XCTAssertEqual(results.map(\.name), ["Binary", "Octal", "Decimal", "Hexadecimal"])
        XCTAssertEqual(results.map(\.value), ["11111111", "377", "255", "ff"])

        let prefixed = try NumberBaseLogic.convertAll(
            "255",
            fromBase: 10,
            uppercase: true,
            includePrefix: true
        )
        XCTAssertEqual(prefixed.map(\.value), ["0b11111111", "0o377", "255", "0xFF"])
    }

    func testBigUIntArithmetic() {
        XCTAssertEqual(BigUInt().decimalString, "0")
        XCTAssertEqual(BigUInt(0).isZero, true)
        XCTAssertEqual(BigUInt(UInt64.max).decimalString, "18446744073709551615")

        var value = BigUInt(999_999_999)
        value.add(1)
        XCTAssertEqual(value.decimalString, "1000000000")
        value.multiply(by: 2)
        XCTAssertEqual(value.decimalString, "2000000000")

        let division = value.divided(by: 3)
        XCTAssertEqual(division.quotient.decimalString, "666666666")
        XCTAssertEqual(division.remainder, 2)

        let zeroDivision = BigUInt().divided(by: 10)
        XCTAssertEqual(zeroDivision.quotient.decimalString, "0")
        XCTAssertEqual(zeroDivision.remainder, 0)
    }

    func testInvalidInputsThrow() {
        XCTAssertThrowsError(try NumberBaseLogic.convert("", fromBase: 10, toBase: 2)) { error in
            XCTAssertEqual(error as? NumberBaseError, .emptyInput)
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("   ", fromBase: 10, toBase: 2)) { error in
            XCTAssertEqual(error as? NumberBaseError, .emptyInput)
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("-", fromBase: 10, toBase: 2)) { error in
            XCTAssertEqual(error as? NumberBaseError, .emptyInput)
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("_", fromBase: 10, toBase: 2)) { error in
            XCTAssertEqual(error as? NumberBaseError, .emptyInput)
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("0x", fromBase: 16, toBase: 10)) { error in
            XCTAssertEqual(error as? NumberBaseError, .emptyInput)
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("2", fromBase: 2, toBase: 10)) { error in
            XCTAssertEqual(error as? NumberBaseError, .invalidDigit("2", base: 2))
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("g", fromBase: 16, toBase: 10)) { error in
            XCTAssertEqual(error as? NumberBaseError, .invalidDigit("g", base: 16))
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("1", fromBase: 1, toBase: 10)) { error in
            XCTAssertEqual(error as? NumberBaseError, .baseOutOfRange(1))
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("1", fromBase: 10, toBase: 37)) { error in
            XCTAssertEqual(error as? NumberBaseError, .baseOutOfRange(37))
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("0x10", fromBase: 10, toBase: 2)) { error in
            XCTAssertEqual(error as? NumberBaseError, .prefixMismatch("0x", base: 10))
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("0b10", fromBase: 16, toBase: 10)) { error in
            XCTAssertEqual(error as? NumberBaseError, .prefixMismatch("0b", base: 16))
        }
    }

    func testCombiningMarkIsNotADigit() {
        XCTAssertThrowsError(try NumberBaseLogic.convert("1\u{0301}", fromBase: 10, toBase: 2)) { error in
            XCTAssertEqual(error as? NumberBaseError, .invalidDigit("1\u{0301}", base: 10))
        }
        XCTAssertThrowsError(try NumberBaseLogic.convert("1e\u{0301}", fromBase: 16, toBase: 10)) { error in
            XCTAssertEqual(error as? NumberBaseError, .invalidDigit("e\u{0301}", base: 16))
        }
    }

    func testThousandsOfDigitsMatchReference() throws {
        func digest(_ text: String) -> String {
            SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        // 期望值为 python3 大整数转换结果的 SHA-256
        let decimal = String(repeating: "1234567890", count: 600)
        let expected = [
            2: "d18d2f032e5c61dc9d747b6c7a39921186889e90dfdb31a3deff17759bda8ba2",
            8: "3cc8a31014b96bc978bde68ced1a4923c3a4772d1372d5542967425cc66f0148",
            16: "e6bf27653bdf988671529b99dabdcd48a46c308367d5f032659567dcd1779d4d",
            36: "2114ed02cf9ba6e961834823152649fa0645b1436007913948ff10aaf3959711",
        ]
        for (base, hash) in expected {
            let converted = try NumberBaseLogic.convert(decimal, fromBase: 10, toBase: base)
            XCTAssertEqual(digest(converted), hash, "10 → \(base)")
            XCTAssertEqual(try NumberBaseLogic.convert(converted, fromBase: base, toBase: 10), decimal, "\(base) → 10")
        }
        XCTAssertEqual(
            digest(try NumberBaseLogic.convert(String(repeating: "f0e1d2c3", count: 700), fromBase: 16, toBase: 10)),
            "fb250c74b87ba06609f7a841c55f46d8c5f67014dd1100cffa9049b83e9c3ce1"
        )
        XCTAssertEqual(
            digest(try NumberBaseLogic.convert(String(repeating: "9", count: 5000), fromBase: 10, toBase: 16)),
            "67607b068d938978312003fa009e2b4198b5ec909c8eefff4114a3bc18ec5bf4"
        )
        // 高位为 1、其余全 0：中间各段都是 0，补零最容易出错
        XCTAssertEqual(
            try NumberBaseLogic.convert("1" + String(repeating: "0", count: 4000), fromBase: 16, toBase: 2),
            "1" + String(repeating: "0", count: 16000)
        )
    }
}
