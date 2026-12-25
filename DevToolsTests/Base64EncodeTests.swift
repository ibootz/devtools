import XCTest
@testable import DevTools

final class Base64EncodeTests: XCTestCase {

    func testEncodeStandard() {
        XCTAssertEqual(Base64EncodeLogic.encode("Hello, World!"), "SGVsbG8sIFdvcmxkIQ==")
        XCTAssertEqual(Base64EncodeLogic.encode("Hello"), "SGVsbG8=")
        XCTAssertEqual(Base64EncodeLogic.encode("中"), "5Lit")
        XCTAssertEqual(Base64EncodeLogic.encode("中文 😀"), "5Lit5paHIPCfmIA=")
        XCTAssertEqual(Base64EncodeLogic.encode(""), "")
    }

    func testEncodeURLSafeAndNoPadding() {
        XCTAssertEqual(Base64EncodeLogic.encode("???"), "Pz8/")
        XCTAssertEqual(
            Base64EncodeLogic.encode("???", options: Base64EncodeOptions(variant: .urlSafe)),
            "Pz8_"
        )
        XCTAssertEqual(Base64EncodeLogic.encode(">>>"), "Pj4+")
        XCTAssertEqual(
            Base64EncodeLogic.encode(">>>", options: Base64EncodeOptions(variant: .urlSafe)),
            "Pj4-"
        )
        XCTAssertEqual(
            Base64EncodeLogic.encode("Hello", options: Base64EncodeOptions(includePadding: false)),
            "SGVsbG8"
        )
        XCTAssertEqual(
            Base64EncodeLogic.encode(
                "subjects?_d=1",
                options: Base64EncodeOptions(variant: .urlSafe, includePadding: false)
            ),
            "c3ViamVjdHM_X2Q9MQ"
        )
    }

    func testWrapAt76() {
        let input = String(repeating: "a", count: 80)
        let unwrapped = Base64EncodeLogic.encode(input)
        let wrapped = Base64EncodeLogic.encode(input, options: Base64EncodeOptions(wrapAt76: true))
        let lines = wrapped.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        XCTAssertEqual(unwrapped.count, 108)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines.map(\.count), [76, 32])
        XCTAssertEqual(lines.joined(), unwrapped)
        XCTAssertFalse(wrapped.hasSuffix("\n"))

        // 长度不足 76 时不换行
        XCTAssertEqual(
            Base64EncodeLogic.encode("Hello", options: Base64EncodeOptions(wrapAt76: true)),
            "SGVsbG8="
        )
        XCTAssertEqual(
            Base64EncodeLogic.encode("", options: Base64EncodeOptions(wrapAt76: true)),
            ""
        )
    }

    func testDecodeTolerantWhitespaceAndMissingPadding() {
        XCTAssertEqual(try Base64EncodeLogic.decode(" SGVsbG8= \n"), "Hello")
        XCTAssertEqual(try Base64EncodeLogic.decode("SGVsbG8"), "Hello")
        XCTAssertEqual(try Base64EncodeLogic.decode("SGVsbG8="), "Hello")
        XCTAssertEqual(try Base64EncodeLogic.decode("SGVs\nbG8 ="), "Hello")
        XCTAssertEqual(try Base64EncodeLogic.decode("YQ"), "a")
        XCTAssertEqual(try Base64EncodeLogic.decode("5Lit5paHIPCfmIA="), "中文 😀")
        XCTAssertEqual(try Base64EncodeLogic.decode(""), "")
        XCTAssertEqual(try Base64EncodeLogic.decode("  \n\t "), "")

        // URL-safe 字母表也能直接解码
        XCTAssertEqual(try Base64EncodeLogic.decode("Pz8_"), "???")
        XCTAssertEqual(try Base64EncodeLogic.decode("Pj4-"), ">>>")
        XCTAssertEqual(
            try Base64EncodeLogic.decode("c3ViamVjdHM_X2Q9MQ"),
            "subjects?_d=1"
        )
    }

    func testDecodeErrors() {
        XCTAssertThrowsError(try Base64EncodeLogic.decode("SGVsbG8*")) { error in
            XCTAssertEqual(error as? Base64EncodeError, .invalidCharacter("*"))
        }
        XCTAssertThrowsError(try Base64EncodeLogic.decode("中文")) { error in
            XCTAssertEqual(error as? Base64EncodeError, .invalidCharacter("中"))
        }
        XCTAssertThrowsError(try Base64EncodeLogic.decode("a")) { error in
            XCTAssertEqual(error as? Base64EncodeError, .invalidLength)
        }
        XCTAssertThrowsError(try Base64EncodeLogic.decode("YQ=")) { error in
            XCTAssertEqual(error as? Base64EncodeError, .invalidPadding)
        }
        XCTAssertThrowsError(try Base64EncodeLogic.decode("SGVsbG8===")) { error in
            XCTAssertEqual(error as? Base64EncodeError, .invalidPadding)
        }
        XCTAssertThrowsError(try Base64EncodeLogic.decode("SGVsbG8=x")) { error in
            XCTAssertEqual(error as? Base64EncodeError, .invalidPadding)
        }
        // 字节 0xFF 不是合法 UTF-8
        XCTAssertThrowsError(try Base64EncodeLogic.decode("/w==")) { error in
            XCTAssertEqual(error as? Base64EncodeError, .invalidUTF8)
        }
    }

    func testRoundTripAcrossOptions() {
        let samples = ["", "a", "Hello, World!", "中文 😀 <>&", String(repeating: "xyz", count: 40)]
        for variant in Base64EncodeVariant.allCases {
            for padding in [true, false] {
                for wrap in [true, false] {
                    let options = Base64EncodeOptions(
                        variant: variant,
                        includePadding: padding,
                        wrapAt76: wrap
                    )
                    for sample in samples {
                        let encoded = Base64EncodeLogic.encode(sample, options: options)
                        XCTAssertEqual(try Base64EncodeLogic.decode(encoded), sample)
                    }
                }
            }
        }
    }

    func testDecodeKeepsLeadingByteOrderMark() throws {
        // printf '\xef\xbb\xbfAB' | base64
        let decoded = try Base64EncodeLogic.decode("77u/QUI=")
        XCTAssertEqual(Array(decoded.utf8), [0xEF, 0xBB, 0xBF, 0x41, 0x42])
        XCTAssertEqual(Base64EncodeLogic.encode(decoded), "77u/QUI=")
        XCTAssertThrowsError(try Base64EncodeLogic.decode("77u//w==")) { error in
            XCTAssertEqual(error as? Base64EncodeError, .invalidUTF8)
        }
    }
}
