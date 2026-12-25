import XCTest
@testable import DevTools

final class HashingTests: XCTestCase {

    func testMD5Vectors() {
        XCTAssertEqual(HashingLogic.hash("abc", algorithm: .md5), "900150983cd24fb0d6963f7d28e17f72")
        XCTAssertEqual(HashingLogic.hash("", algorithm: .md5), "d41d8cd98f00b204e9800998ecf8427e")
        XCTAssertEqual(HashingLogic.hash("你好", algorithm: .md5), "7eca689f0d3389d9dea66ae112e5cfd7")
    }

    func testSHA1Vectors() {
        XCTAssertEqual(HashingLogic.hash("abc", algorithm: .sha1), "a9993e364706816aba3e25717850c26c9cd0d89d")
        XCTAssertEqual(HashingLogic.hash("", algorithm: .sha1), "da39a3ee5e6b4b0d3255bfef95601890afd80709")
    }

    func testSHA256Vectors() {
        XCTAssertEqual(HashingLogic.hash("abc", algorithm: .sha256), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(HashingLogic.hash("", algorithm: .sha256), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(HashingLogic.hash("你好", algorithm: .sha256), "670d9743542cae3ea7ebe36af56bd53648b0a1126162e78d81a32934a711302e")
    }

    func testSHA384AndSHA512Vectors() {
        XCTAssertEqual(
            HashingLogic.hash("abc", algorithm: .sha384),
            "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7"
        )
        XCTAssertEqual(
            HashingLogic.hash("abc", algorithm: .sha512),
            "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f"
        )
    }

    func testUppercaseOption() {
        XCTAssertEqual(
            HashingLogic.hash("abc", algorithm: .md5, uppercase: true),
            "900150983CD24FB0D6963F7D28E17F72"
        )
        XCTAssertEqual(
            HashingLogic.hash("abc", algorithm: .sha1, uppercase: true),
            "A9993E364706816ABA3E25717850C26C9CD0D89D"
        )
        XCTAssertEqual(
            HashingLogic.hash("abc", algorithm: .sha256, uppercase: true),
            "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD"
        )
    }

    func testAllHashes() {
        let results = HashingLogic.allHashes(of: "abc")
        XCTAssertEqual(results.map(\.algorithm), [.md5, .sha1, .sha256, .sha384, .sha512])
        XCTAssertEqual(results.map(\.value), [
            "900150983cd24fb0d6963f7d28e17f72",
            "a9993e364706816aba3e25717850c26c9cd0d89d",
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7",
            "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f",
        ])

        let upper = HashingLogic.allHashes(of: "abc", uppercase: true)
        XCTAssertEqual(upper.first?.value, "900150983CD24FB0D6963F7D28E17F72")
    }

    func testDataOverload() {
        XCTAssertEqual(
            HashingLogic.hash(data: Data("abc".utf8), algorithm: .sha256),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
        XCTAssertEqual(
            HashingLogic.hash(data: Data(), algorithm: .md5),
            "d41d8cd98f00b204e9800998ecf8427e"
        )
    }

    func testAlgorithmMetadata() {
        XCTAssertEqual(HashAlgorithm.allCases.map(\.rawValue), ["MD5", "SHA-1", "SHA-256", "SHA-384", "SHA-512"])
        XCTAssertEqual(HashAlgorithm.allCases.map(\.title), ["MD5", "SHA-1", "SHA-256", "SHA-384", "SHA-512"])
        XCTAssertEqual(HashAlgorithm.allCases.map(\.id), ["MD5", "SHA-1", "SHA-256", "SHA-384", "SHA-512"])
    }
}
