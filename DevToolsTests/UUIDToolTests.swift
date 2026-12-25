import XCTest
@testable import DevTools

final class UUIDToolTests: XCTestCase {

    // MARK: - 生成

    func testUUIDv1Deterministic() throws {
        let date = Date(timeIntervalSince1970: 1_601_609_234.299)
        let uuid = try UUIDToolLogic.uuidV1(
            timestamp: date,
            clockSequence: 0x1833,
            node: [0xd3, 0xe5, 0x2d, 0x6b, 0x40, 0xea]
        )
        XCTAssertEqual(uuid, "2a4c74b0-045f-11eb-9833-d3e52d6b40ea")

        let decoded = try UUIDToolLogic.decodeUUID(uuid)
        XCTAssertEqual(decoded.version, 1)
        XCTAssertEqual(decoded.timestampMilliseconds, 1_601_609_234_299)
        XCTAssertEqual(decoded.clockSequence, 0x1833)
        XCTAssertEqual(decoded.node, "d3:e5:2d:6b:40:ea")
        XCTAssertEqual(decoded.variant, "Standard (DCE 1.1, ISO/IEC 11578:1996)")
    }

    func testUUIDv1RandomDefaultsAndClockMask() throws {
        let uuid = try UUIDToolLogic.uuidV1(
            timestamp: Date(timeIntervalSince1970: 1_601_609_234.299),
            random: .constant(0xAB)
        )
        let decoded = try UUIDToolLogic.decodeUUID(uuid)
        // 0xABAB & 0x3FFF == 0x2BAB
        XCTAssertEqual(decoded.clockSequence, 0x2BAB)
        XCTAssertEqual(decoded.node, "ab:ab:ab:ab:ab:ab")

        let masked = try UUIDToolLogic.uuidV1(
            timestamp: Date(timeIntervalSince1970: 0),
            clockSequence: 0xFFFF,
            node: [1, 2, 3, 4, 5, 6]
        )
        XCTAssertEqual(try UUIDToolLogic.decodeUUID(masked).clockSequence, 0x3FFF)
    }

    func testUUIDv4Deterministic() {
        XCTAssertEqual(
            UUIDToolLogic.uuidV4(random: .constant(0)),
            "00000000-0000-4000-8000-000000000000"
        )
        XCTAssertEqual(
            UUIDToolLogic.uuidV4(random: .constant(0xFF)),
            "ffffffff-ffff-4fff-bfff-ffffffffffff"
        )
    }

    func testUUIDv3AndV5RFCVectors() throws {
        let dns = UUIDToolLogic.Namespace.dns
        XCTAssertEqual(try UUIDToolLogic.uuidV3(namespace: dns, name: "www.widgets.com"), "3d813cbb-47fb-32ba-91df-831e1593ac29")
        XCTAssertEqual(try UUIDToolLogic.uuidV5(namespace: dns, name: "www.widgets.com"), "21f7f8de-8051-5b89-8680-0195ef798b6a")
        XCTAssertEqual(try UUIDToolLogic.uuidV3(namespace: dns, name: "python.org"), "6fa459ea-ee8a-3ca4-894e-db77e160355e")
        XCTAssertEqual(try UUIDToolLogic.uuidV5(namespace: dns, name: "python.org"), "886313e1-3b8a-5372-9b90-0c9aee199e5d")

        XCTAssertEqual(try UUIDToolLogic.decodeUUID(try UUIDToolLogic.uuidV3(namespace: dns, name: "x")).version, 3)
        XCTAssertEqual(try UUIDToolLogic.decodeUUID(try UUIDToolLogic.uuidV5(namespace: dns, name: "x")).version, 5)
        XCTAssertEqual(UUIDToolLogic.Namespace.url, "6ba7b811-9dad-11d1-80b4-00c04fd430c8")
        XCTAssertEqual(UUIDToolLogic.Namespace.oid, "6ba7b812-9dad-11d1-80b4-00c04fd430c8")
        XCTAssertEqual(UUIDToolLogic.Namespace.x500, "6ba7b814-9dad-11d1-80b4-00c04fd430c8")
    }

    // MARK: - 解码

    func testGenerateDispatchesEachKind() throws {
        func one(_ kind: UUIDGenerateKind) throws -> String {
            let values = try UUIDToolLogic.generate(kind, count: 1, name: "python.org", random: .constant(0xFF))
            XCTAssertEqual(values.count, 1)
            return try XCTUnwrap(values.first)
        }
        XCTAssertEqual(try UUIDToolLogic.decodeUUID(one(.uuidV1)).version, 1)
        XCTAssertEqual(try one(.uuidV3), "6fa459ea-ee8a-3ca4-894e-db77e160355e")
        XCTAssertEqual(try one(.uuidV4), "ffffffff-ffff-4fff-bfff-ffffffffffff")
        XCTAssertEqual(try one(.uuidV5), "886313e1-3b8a-5372-9b90-0c9aee199e5d")
        XCTAssertEqual(try UUIDToolLogic.decodeULID(one(.ulid)).randomness, "ZZZZZZZZZZZZZZZZ")
        XCTAssertEqual(try one(.nanoID), try UUIDToolLogic.nanoID(random: .constant(0xFF)))
        guard case .objectID = try UUIDToolLogic.decode(one(.objectID)) else {
            return XCTFail("应生成 ObjectID")
        }
    }

    func testGenerateClampsCount() throws {
        for (requested, expected) in [(-5, 1), (0, 1), (1, 1), (3, 3), (100, 100), (101, 100)] {
            XCTAssertEqual(try UUIDToolLogic.generate(.uuidV4, count: requested).count, expected)
        }
        // 每一项独立生成
        XCTAssertEqual(Set(try UUIDToolLogic.generate(.uuidV4, count: 100)).count, 100)
    }

    func testGenerateUppercaseOnlyAffectsUUID() throws {
        for kind in UUIDGenerateKind.allCases {
            let value = try XCTUnwrap(
                UUIDToolLogic.generate(kind, count: 1, uppercase: true, name: "x", random: .constant(0x1B)).first
            )
            switch kind {
            case .uuidV1, .uuidV3, .uuidV4, .uuidV5, .ulid:
                XCTAssertEqual(value, value.uppercased(), kind.title)
            case .nanoID, .objectID:
                XCTAssertNotEqual(value, value.uppercased(), kind.title)
            }
        }
    }

    func testGenerateErrors() {
        XCTAssertThrowsError(try UUIDToolLogic.generate(.uuidV5, count: 2, name: "")) { error in
            XCTAssertEqual(error as? UUIDToolError, .emptyName)
        }
        XCTAssertThrowsError(try UUIDToolLogic.generate(.uuidV3, count: 2, namespace: "bad", name: "x")) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidUUID("bad"))
        }
    }

    func testDecodeUUIDv1Fields() throws {
        let decoded = try UUIDToolLogic.decodeUUID("2A4C83D8-045F-11EB-9833-D3E52D6B40EA")
        XCTAssertEqual(decoded.normalized, "2a4c83d8-045f-11eb-9833-d3e52d6b40ea")
        XCTAssertEqual(decoded.raw, "2a:4c:83:d8:04:5f:11:eb:98:33:d3:e5:2d:6b:40:ea")
        XCTAssertEqual(decoded.version, 1)
        XCTAssertEqual(decoded.versionDescription, "1 (time and node based)")
        XCTAssertEqual(decoded.variant, "Standard (DCE 1.1, ISO/IEC 11578:1996)")
        XCTAssertEqual(decoded.timestampMilliseconds, 1_601_609_234_299)
        XCTAssertEqual(decoded.timestamp?.timeIntervalSince1970 ?? 0, 1_601_609_234.299, accuracy: 0.001)
        XCTAssertEqual(decoded.clockSequence, 6195)
        XCTAssertEqual(decoded.node, "d3:e5:2d:6b:40:ea")

        let second = try UUIDToolLogic.decodeUUID("30352ff0-0493-11eb-a25f-acde48001122")
        XCTAssertEqual(second.clockSequence, 8799)
    }

    func testDecodeUUIDVariantsAndRawForms() throws {
        let v4 = try UUIDToolLogic.decodeUUID("00000000-0000-4000-8000-000000000000")
        XCTAssertEqual(v4.version, 4)
        XCTAssertEqual(v4.versionDescription, "4 (random)")
        XCTAssertNil(v4.timestampMilliseconds)
        XCTAssertNil(v4.timestamp)
        XCTAssertNil(v4.clockSequence)
        XCTAssertNil(v4.node)

        XCTAssertEqual(
            try UUIDToolLogic.decodeUUID("00000000-0000-4000-0000-000000000000").variant,
            "Reserved (NCS backward compatible)"
        )
        XCTAssertEqual(
            try UUIDToolLogic.decodeUUID("00000000-0000-4000-c000-000000000000").variant,
            "Reserved (Microsoft GUID)"
        )
        XCTAssertEqual(
            try UUIDToolLogic.decodeUUID("00000000-0000-4000-e000-000000000000").variant,
            "Reserved (future use)"
        )

        // 32 位裸十六进制与花括号形式
        XCTAssertEqual(
            try UUIDToolLogic.decodeUUID("00000000000040008000000000000000").normalized,
            "00000000-0000-4000-8000-000000000000"
        )
        XCTAssertEqual(
            try UUIDToolLogic.decodeUUID("{00000000-0000-4000-8000-000000000000}").normalized,
            "00000000-0000-4000-8000-000000000000"
        )
    }

    // MARK: - ULID

    func testULIDDeterministicAndDecode() throws {
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let value = try UUIDToolLogic.ulid(timestamp: timestamp, random: .constant(0))
        XCTAssertEqual(value, "01HF7YAT000000000000000000")
        XCTAssertEqual(value.count, 26)

        let decoded = try UUIDToolLogic.decodeULID(value.lowercased())
        XCTAssertEqual(decoded.normalized, value)
        XCTAssertEqual(decoded.timestampMilliseconds, 1_700_000_000_000)
        XCTAssertEqual(decoded.timestamp.timeIntervalSince1970, 1_700_000_000, accuracy: 0.001)
        XCTAssertEqual(decoded.randomness, "0000000000000000")
        XCTAssertEqual(decoded.randomBytesHex, "00000000000000000000")

        let withRandom = try UUIDToolLogic.ulid(timestamp: timestamp, random: .constant(0xFF))
        XCTAssertEqual(withRandom, "01HF7YAT00ZZZZZZZZZZZZZZZZ")
    }

    // MARK: - Nano ID / ObjectID

    func testNanoIDDeterministicAndRejectionSampling() throws {
        let value = try UUIDToolLogic.nanoID(
            size: 8,
            alphabet: "abcdef",
            random: .repeating([0, 1, 2, 3, 4, 5, 6, 7, 8, 9])
        )
        // mask = 7；索引 6、7 被拒绝采样跳过，接受序列为 0,1,2,3,4,5,0,1
        XCTAssertEqual(value, "abcdefab")

        let defaultAlphabetZero = try UUIDToolLogic.nanoID(size: 21, random: .constant(0))
        XCTAssertEqual(defaultAlphabetZero, String(repeating: "_", count: 21))

        let digits = try UUIDToolLogic.nanoID(size: 10, alphabet: "0123456789", random: .constant(5))
        XCTAssertEqual(digits, String(repeating: "5", count: 10))
    }

    func testObjectIDDeterministicAndDecode() throws {
        let value = try UUIDToolLogic.objectID(
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            random: .repeating([1, 2, 3, 4, 5]),
            counter: 0xABC
        )
        XCTAssertEqual(value, "6553f1000102030405000abc")
        XCTAssertEqual(value.count, 24)

        let decoded = try UUIDToolLogic.decodeObjectID("6553F1000102030405000ABC")
        XCTAssertEqual(decoded.normalized, value)
        XCTAssertEqual(decoded.timestampSeconds, 1_700_000_000)
        XCTAssertEqual(decoded.timestamp.timeIntervalSince1970, 1_700_000_000, accuracy: 0.001)
        XCTAssertEqual(decoded.randomHex, "0102030405")
        XCTAssertEqual(decoded.counter, 0xABC)
    }

    func testDecodeAutoDetect() throws {
        if case .uuid(let decoded) = try UUIDToolLogic.decode("00000000-0000-4000-8000-000000000000") {
            XCTAssertEqual(decoded.version, 4)
        } else {
            XCTFail("应识别为 UUID")
        }
        if case .ulid(let decoded) = try UUIDToolLogic.decode("01HF7YAT000000000000000000") {
            XCTAssertEqual(decoded.timestampMilliseconds, 1_700_000_000_000)
        } else {
            XCTFail("应识别为 ULID")
        }
        if case .objectID(let decoded) = try UUIDToolLogic.decode("6553f1000102030405000abc") {
            XCTAssertEqual(decoded.counter, 0xABC)
        } else {
            XCTFail("应识别为 ObjectID")
        }
    }

    // MARK: - 错误

    func testInvalidInputsThrow() {
        XCTAssertThrowsError(try UUIDToolLogic.decodeUUID("not-a-uuid")) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidUUID("not-a-uuid"))
        }
        XCTAssertThrowsError(try UUIDToolLogic.decodeUUID("   ")) { error in
            XCTAssertEqual(error as? UUIDToolError, .emptyInput)
        }
        XCTAssertThrowsError(try UUIDToolLogic.decodeULID("01HF7YAT0")) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidULID("01HF7YAT0"))
        }
        let tooLargeFirstChar = "Z" + String(repeating: "0", count: 25)
        XCTAssertThrowsError(try UUIDToolLogic.decodeULID(tooLargeFirstChar)) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidULID(tooLargeFirstChar))
        }
        let invalidAlphabet = "01HF7YAT00" + String(repeating: "U", count: 16)
        XCTAssertThrowsError(try UUIDToolLogic.decodeULID(invalidAlphabet)) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidULID(invalidAlphabet))
        }
        XCTAssertThrowsError(try UUIDToolLogic.decodeObjectID("6553f1000102030405000ab")) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidObjectID("6553f1000102030405000ab"))
        }
        XCTAssertThrowsError(try UUIDToolLogic.decode("???")) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidInput("???"))
        }
        XCTAssertThrowsError(try UUIDToolLogic.uuidV1(node: [1, 2, 3])) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidNodeLength(3))
        }
        XCTAssertThrowsError(try UUIDToolLogic.uuidV3(namespace: "bad", name: "x")) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidUUID("bad"))
        }
        XCTAssertThrowsError(try UUIDToolLogic.uuidV3(namespace: UUIDToolLogic.Namespace.dns, name: "")) { error in
            XCTAssertEqual(error as? UUIDToolError, .emptyName)
        }
        XCTAssertThrowsError(try UUIDToolLogic.nanoID(size: 0)) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidNanoIDSize(0))
        }
        XCTAssertThrowsError(try UUIDToolLogic.nanoID(size: 5, alphabet: "")) { error in
            XCTAssertEqual(error as? UUIDToolError, .emptyAlphabet)
        }
        XCTAssertThrowsError(try UUIDToolLogic.uuidV1(timestamp: Date(timeIntervalSince1970: -20_000_000_000))) { error in
            XCTAssertEqual(error as? UUIDToolError, .timestampOutOfRange)
        }
        XCTAssertThrowsError(try UUIDToolLogic.ulid(timestamp: Date(timeIntervalSince1970: -1))) { error in
            XCTAssertEqual(error as? UUIDToolError, .timestampOutOfRange)
        }
        XCTAssertThrowsError(try UUIDToolLogic.objectID(timestamp: Date(timeIntervalSince1970: -1))) { error in
            XCTAssertEqual(error as? UUIDToolError, .timestampOutOfRange)
        }
    }

    func testUUIDv1RandomNodeSetsMulticastBit() throws {
        // RFC 4122 §4.5 / RFC 9562 §6.10：随机 node 首字节最低位必须置 1
        let uuid = try UUIDToolLogic.uuidV1(random: .constant(0xAA))
        XCTAssertEqual(try UUIDToolLogic.decodeUUID(uuid).node, "ab:aa:aa:aa:aa:aa")
        // 调用方显式给出的 node 原样使用
        let explicit = try UUIDToolLogic.uuidV1(node: [0xAA, 1, 2, 3, 4, 5])
        XCTAssertEqual(try UUIDToolLogic.decodeUUID(explicit).node, "aa:01:02:03:04:05")
    }

    func testExtremeTimestampsThrowInsteadOfTrapping() {
        for seconds in [1e300, -1e300, 1e19, -1e19, .infinity, .nan] {
            let date = Date(timeIntervalSince1970: seconds)
            XCTAssertThrowsError(try UUIDToolLogic.uuidV1(timestamp: date)) { error in
                XCTAssertEqual(error as? UUIDToolError, .timestampOutOfRange)
            }
            XCTAssertThrowsError(try UUIDToolLogic.ulid(timestamp: date)) { error in
                XCTAssertEqual(error as? UUIDToolError, .timestampOutOfRange)
            }
            XCTAssertThrowsError(try UUIDToolLogic.objectID(timestamp: date)) { error in
                XCTAssertEqual(error as? UUIDToolError, .timestampOutOfRange)
            }
        }
    }

    func testDecodeRejectsLookalikeCharacters() {
        let combiningHex = String(repeating: "0", count: 31) + "0\u{0301}"
        XCTAssertThrowsError(try UUIDToolLogic.decodeUUID(combiningHex)) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidUUID(combiningHex))
        }
        let combiningObjectID = String(repeating: "0", count: 23) + "0\u{0301}"
        XCTAssertThrowsError(try UUIDToolLogic.decodeObjectID(combiningObjectID)) { error in
            XCTAssertEqual(error as? UUIDToolError, .invalidObjectID(combiningObjectID))
        }
        // ı（U+0131）大写后是 I、ſ（U+017F）大写后是 S，都不在 Crockford 字母表里
        for text in [String(repeating: "\u{0131}", count: 26), "0" + String(repeating: "\u{017F}", count: 25)] {
            XCTAssertThrowsError(try UUIDToolLogic.decodeULID(text)) { error in
                XCTAssertEqual(error as? UUIDToolError, .invalidULID(text))
            }
        }
    }
}
