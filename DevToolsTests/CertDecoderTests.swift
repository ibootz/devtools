import XCTest
@testable import DevTools

final class CertDecoderTests: XCTestCase {

    /// 测试用自签证书（CN=DevTools Test，RSA 2048 + SHA-256），仅含证书、不含私钥。
    /// 由 openssl 在临时目录生成后嵌入为常量。
    private static let certificatePEM = """
    -----BEGIN CERTIFICATE-----
    MIIDLjCCAhagAwIBAgIURGV2dG9vbHNUZXN0U2VyaWFsMDEwDQYJKoZIhvcNAQEL
    BQAwODEWMBQGA1UEAwwNRGV2VG9vbHMgVGVzdDERMA8GA1UECgwIRGV2VG9vbHMx
    CzAJBgNVBAYTAlVTMB4XDTI2MTIyNTAwNDIyMloXDTM2MTIyMjAwNDIyMlowODEW
    MBQGA1UEAwwNRGV2VG9vbHMgVGVzdDERMA8GA1UECgwIRGV2VG9vbHMxCzAJBgNV
    BAYTAlVTMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAzxDoYVa42iRx
    wYckpobBjdUgKD7mU0mcUQc48nbeMj2Ybtns2ovQgBl2rAbOmfvSd9CVP2msOkaN
    roZBF9gbKemuKMxGwRJTPH5YQADKiwtx6KKzrS1afwtPFEuQZvMMFskGErzjXqZV
    CMCetj4xqubK7kETMV0pGe0yg/Pren1Q4Dzgi0zHQ1PGAI/oi1uhHEkviANvdYSq
    /YwU3pns3aIrS1xlTB4Tz+Cbb6bXd8wO7hCK7NC0/yhHDybMU5yrEA+98YWWRAGA
    OfFnbVDPCt53Jbz4uOHP2C0laxEXsA2EhflxsZmHsuHuw0fTB28cCPKxBMLmXSLL
    XawoQQBXvwIDAQABozAwLjAsBgNVHREEJTAjggtleGFtcGxlLmNvbYIOZGV2dG9v
    bHMubG9jYWyHBH8AAAEwDQYJKoZIhvcNAQELBQADggEBALowCo4gVnOIDf2pq2MM
    vgNnDjoyo32ArtZ3ZE0g4wWDGja8CbqIWZYF+dY7iXsxdKw0bwQ+SdUDkBEA8fYD
    bROS1RT3XDi/fphL13RIz0aS2Is0o242CdlUVfvUP0BW6bk+lolQ7kA/zawug0TA
    1FaJKU9dhiCjil5t+nphevxI47Y9xXI0tBXORoLu+SNxQutieZO6zSSMBr78Hiag
    Wd8UvmbZZifUJ1jjXHi+r2Mo6yLIwg6024ao5Xuu8uYH/xo3WPiYW7ov22y4rbPp
    Y1WXIusrH3C2qKhTioYREKBfRVmkiHY9ccbbWKxioWot/m2GIgH7luj2EpifEQYA
    AMY=
    -----END CERTIFICATE-----
    """

    private let expectedSerial = "446576746F6F6C735465737453657269616C3031"

    // MARK: - 测试

    func testDecodePEMSubjectAndIssuer() throws {
        let decoded = try CertDecoderLogic.decode(Self.certificatePEM)
        XCTAssertEqual(decoded.subjectSummary, "DevTools Test")
        XCTAssertEqual(decoded.value(for: "Subject Summary"), "DevTools Test")
        XCTAssertEqual(decoded.value(for: "Subject"), "CN=DevTools Test, O=DevTools, C=US")
        XCTAssertEqual(decoded.value(for: "Issuer"), "CN=DevTools Test, O=DevTools, C=US")
        XCTAssertEqual(decoded.value(for: "Version"), "3")
        XCTAssertNil(decoded.value(for: "不存在的字段"))

        XCTAssertTrue(decoded.text.hasPrefix("Certificate:\n"))
        XCTAssertTrue(decoded.text.contains("Subject Summary: DevTools Test"))
        XCTAssertTrue(decoded.text.contains("Subject: CN=DevTools Test, O=DevTools, C=US"))
        XCTAssertTrue(decoded.text.contains("Issuer: CN=DevTools Test, O=DevTools, C=US"))
        XCTAssertEqual(decoded.text, try CertDecoderLogic.decodeText(Self.certificatePEM))
    }

    func testDecodePEMSerialAndValidity() throws {
        let decoded = try CertDecoderLogic.decode(Self.certificatePEM)
        XCTAssertEqual(decoded.serialNumber, expectedSerial)
        XCTAssertEqual(decoded.value(for: "Serial Number"), expectedSerial)
        XCTAssertEqual(decoded.value(for: "Not Before"), "2026-12-25T00:42:22Z")
        XCTAssertEqual(decoded.value(for: "Not After"), "2036-12-22T00:42:22Z")
        XCTAssertTrue(decoded.text.contains("Serial Number: \(expectedSerial)"))
        XCTAssertTrue(decoded.text.contains("Not Before: 2026-12-25T00:42:22Z"))
        XCTAssertTrue(decoded.text.contains("Not After: 2036-12-22T00:42:22Z"))

        // 字段顺序稳定
        let labels = decoded.fields.map(\.label)
        XCTAssertEqual(labels, [
            "Subject Summary",
            "Subject",
            "Issuer",
            "Serial Number",
            "Version",
            "Not Before",
            "Not After",
            "Public Key Algorithm",
            "Signature Algorithm",
            "Subject Alternative Name",
        ])
    }

    func testDecodePEMAlgorithmsAndSAN() throws {
        let decoded = try CertDecoderLogic.decode(Self.certificatePEM)
        XCTAssertEqual(decoded.value(for: "Public Key Algorithm"), "RSA (1.2.840.113549.1.1.1)")
        XCTAssertEqual(decoded.value(for: "Signature Algorithm"), "sha256WithRSAEncryption (1.2.840.113549.1.1.11)")

        let san = decoded.value(for: "Subject Alternative Name") ?? ""
        XCTAssertTrue(san.contains("DNS Name: example.com"))
        XCTAssertTrue(san.contains("DNS Name: devtools.local"))
        XCTAssertTrue(san.contains("IP Address: 127.0.0.1"))
        XCTAssertFalse(san.contains("Critical: No"))
        XCTAssertEqual(san.components(separatedBy: "\n").count, 3)

        XCTAssertTrue(decoded.text.contains("Subject Alternative Name:"))
        XCTAssertTrue(decoded.text.contains("    DNS Name: example.com"))
        XCTAssertTrue(decoded.text.contains("    IP Address: 127.0.0.1"))
    }

    func testDecodeMultipleCertificatesUsesFirst() throws {
        // 两个相同证书拼接：取第一个即可
        let duplicated = Self.certificatePEM + "\n" + Self.certificatePEM
        let fromDuplicate = try CertDecoderLogic.decode(duplicated)
        XCTAssertEqual(fromDuplicate.subjectSummary, "DevTools Test")
        XCTAssertEqual(fromDuplicate.serialNumber, expectedSerial)

        // 第一个之后的块损坏，不影响取首个
        let withBrokenSecond = Self.certificatePEM + "\n-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n"
        let fromBrokenSecond = try CertDecoderLogic.decode(withBrokenSecond)
        XCTAssertEqual(fromBrokenSecond.serialNumber, expectedSerial)

        // 证书前带 openssl 输出常见的 Bag Attributes 等噪音
        let withLeadingNoise = "Bag Attributes\n    friendlyName: devtools\n    localKeyID: 01 02 03\n" + Self.certificatePEM
        let fromNoise = try CertDecoderLogic.decode(withLeadingNoise)
        XCTAssertEqual(fromNoise.subjectSummary, "DevTools Test")

        // 证书后附带说明文字
        let withTrailingNoise = Self.certificatePEM + "\n备注：测试证书\n"
        XCTAssertEqual(try CertDecoderLogic.decode(withTrailingNoise).serialNumber, expectedSerial)
    }

    func testDecodeCRLFAndWhitespaceTolerance() throws {
        let crlf = Self.certificatePEM.replacingOccurrences(of: "\n", with: "\r\n")
        let decoded = try CertDecoderLogic.decode(crlf)
        XCTAssertEqual(decoded.subjectSummary, "DevTools Test")
        XCTAssertEqual(decoded.serialNumber, expectedSerial)

        let padded = "\n\n  \(Self.certificatePEM)  \n\n"
        XCTAssertEqual(try CertDecoderLogic.decode(padded).subjectSummary, "DevTools Test")

        // 证书块的 base64 内插入空白仍能解析
        let compact = Self.certificatePEM
            .components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") && !$0.isEmpty }
            .joined()
        let broken = "-----BEGIN CERTIFICATE-----\n\(compact.prefix(40))  \(compact.dropFirst(40))\n-----END CERTIFICATE-----"
        XCTAssertEqual(try CertDecoderLogic.decode(broken).serialNumber, expectedSerial)
    }

    func testDecodeDERAndBase64Text() throws {
        let der = try XCTUnwrap(CertDecoderLogic.extractFirstPEMCertificate(from: Self.certificatePEM))
        XCTAssertFalse(der.isEmpty)

        let fromDER = try CertDecoderLogic.decode(der: der)
        XCTAssertEqual(fromDER.subjectSummary, "DevTools Test")
        XCTAssertEqual(fromDER.serialNumber, expectedSerial)
        XCTAssertEqual(fromDER.value(for: "Subject"), "CN=DevTools Test, O=DevTools, C=US")
        XCTAssertEqual(try CertDecoderLogic.decodeText(der: der), fromDER.text)

        // 无 PEM 头的裸 Base64 文本（含换行）
        let base64Body = Self.certificatePEM
            .components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") && !$0.isEmpty }
            .joined(separator: "\n")
        let fromBase64Text = try CertDecoderLogic.decode(base64Body)
        XCTAssertEqual(fromBase64Text.subjectSummary, "DevTools Test")
        XCTAssertEqual(fromBase64Text.serialNumber, expectedSerial)
        XCTAssertEqual(try CertDecoderLogic.decodeText(base64Body), fromDER.text)

        XCTAssertEqual(CertDecoderLogic.beginMarker, "-----BEGIN CERTIFICATE-----")
        XCTAssertEqual(CertDecoderLogic.endMarker, "-----END CERTIFICATE-----")
    }

    /// 复现：末尾 `=` 被去掉的证书，PEM 与裸 Base64 都应能解；多余的 `=` 沿用系统解码器原有的宽松行为。
    func testDecodeWithoutPadding() throws {
        let body = Self.certificatePEM
            .components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") && !$0.isEmpty }
            .joined(separator: "\n")
        XCTAssertTrue(body.hasSuffix("="), "证书数据须带填充，否则本用例没有意义")
        let unpadded = body.replacingOccurrences(of: "=", with: "")

        for base64 in [unpadded, body + "="] {
            XCTAssertEqual(try CertDecoderLogic.decode(base64).serialNumber, expectedSerial)
            let pem = "\(CertDecoderLogic.beginMarker)\n\(base64)\n\(CertDecoderLogic.endMarker)"
            XCTAssertEqual(try CertDecoderLogic.decode(pem).serialNumber, expectedSerial)
        }
    }

    func testExtractFirstPEMCertificate() {
        XCTAssertNil(CertDecoderLogic.extractFirstPEMCertificate(from: "no pem here"))
        XCTAssertNil(CertDecoderLogic.extractFirstPEMCertificate(from: "-----BEGIN CERTIFICATE-----\nAAAA\n"))
        XCTAssertNil(CertDecoderLogic.extractFirstPEMCertificate(from: "-----BEGIN CERTIFICATE-----\n!!!!\n-----END CERTIFICATE-----"))
        XCTAssertNil(CertDecoderLogic.extractFirstPEMCertificate(from: "-----BEGIN CERTIFICATE-----\n\n-----END CERTIFICATE-----"))

        let der = CertDecoderLogic.extractFirstPEMCertificate(from: Self.certificatePEM)
        XCTAssertNotNil(der)
        XCTAssertEqual(der?.first, UInt8(0x30)) // DER SEQUENCE 标签
    }

    func testInvalidInputsThrow() {
        XCTAssertThrowsError(try CertDecoderLogic.decode("")) { error in
            XCTAssertEqual(error as? CertDecoderError, .emptyInput)
        }
        XCTAssertThrowsError(try CertDecoderLogic.decode("   \n\t ")) { error in
            XCTAssertEqual(error as? CertDecoderError, .emptyInput)
        }
        XCTAssertThrowsError(try CertDecoderLogic.decode(der: Data())) { error in
            XCTAssertEqual(error as? CertDecoderError, .emptyInput)
        }

        // 非证书文本 → invalidCertificate
        XCTAssertThrowsError(try CertDecoderLogic.decode("not a certificate")) { error in
            guard let certError = error as? CertDecoderError, case .invalidCertificate = certError else {
                return XCTFail("应抛 invalidCertificate，实际：\(error)")
            }
        }
        // 合法 Base64 但不是证书
        XCTAssertThrowsError(try CertDecoderLogic.decode("-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----")) { error in
            guard let certError = error as? CertDecoderError, case .invalidCertificate = certError else {
                return XCTFail("应抛 invalidCertificate，实际：\(error)")
            }
        }
        // 非 DER 字节
        XCTAssertThrowsError(try CertDecoderLogic.decode(der: Data([0x30, 0x00]))) { error in
            guard let certError = error as? CertDecoderError, case .invalidCertificate = certError else {
                return XCTFail("应抛 invalidCertificate，实际：\(error)")
            }
        }

        // 缺少 END 标记或 Base64 非法 → invalidPEM
        XCTAssertThrowsError(try CertDecoderLogic.decode("-----BEGIN CERTIFICATE-----\nAAAA\n")) { error in
            guard let certError = error as? CertDecoderError, case .invalidPEM = certError else {
                return XCTFail("应抛 invalidPEM，实际：\(error)")
            }
        }
        XCTAssertThrowsError(try CertDecoderLogic.decode("-----BEGIN CERTIFICATE-----\n!!!!\n-----END CERTIFICATE-----")) { error in
            guard let certError = error as? CertDecoderError, case .invalidPEM = certError else {
                return XCTFail("应抛 invalidPEM，实际：\(error)")
            }
        }
        XCTAssertThrowsError(try CertDecoderLogic.decode("-----BEGIN CERTIFICATE-----\n\n-----END CERTIFICATE-----")) { error in
            guard let certError = error as? CertDecoderError, case .invalidPEM = certError else {
                return XCTFail("应抛 invalidPEM，实际：\(error)")
            }
        }

        // decodeText / decodeText(der:) 同样抛错
        XCTAssertThrowsError(try CertDecoderLogic.decodeText(""))
        XCTAssertThrowsError(try CertDecoderLogic.decodeText(der: Data([0x00])))
    }

    func testToolMetadata() {
        let tool = CertDecoderTool.tool
        XCTAssertEqual(tool.id, "certdecoder")
        XCTAssertEqual(tool.name, "证书解码 (X.509)")
        XCTAssertEqual(tool.subtitle, "解析 PEM 证书为可读文本")
        XCTAssertEqual(tool.icon, "checkmark.seal")
        XCTAssertEqual(tool.category, .encoder)
        XCTAssertEqual(tool.keywords, ["Certificate", "X.509", "PEM", "证书"])
    }

    func testOpenSSLCertificateWithDomainComponents() throws {
        // openssl req -x509 -newkey ed25519 -subj "/DC=com/DC=example/UID=u1/CN=测试" -set_serial 0x1234
        let pem = """
        -----BEGIN CERTIFICATE-----
        MIIBqjCCAVygAwIBAgICEjQwBQYDK2VwMFMxEzARBgoJkiaJk/IsZAEZFgNjb20x
        FzAVBgoJkiaJk/IsZAEZFgdleGFtcGxlMRIwEAYKCZImiZPyLGQBAQwCdTExDzAN
        BgNVBAMMBua1i+ivlTAgFw05OTEyMzEyMzU5NTlaGA85OTk5MTIzMTIzNTk1OVow
        UzETMBEGCgmSJomT8ixkARkWA2NvbTEXMBUGCgmSJomT8ixkARkWB2V4YW1wbGUx
        EjAQBgoJkiaJk/IsZAEBDAJ1MTEPMA0GA1UEAwwG5rWL6K+VMCowBQYDK2VwAyEA
        PcLfGWf+lftP+2PZyj8uxJCV/iqGzmJCi6eUBE/i+P+jUjBQMB0GA1UdDgQWBBQy
        tV7+urRFGx9LrKfWZXxNhxR4VDAPBgNVHRMBAf8EBTADAQH/MB4GA1UdEQQXMBWC
        DWEuZXhhbXBsZS5jb22HBAoAAAEwBQYDK2VwA0EAmrmmCCYfa9tuwSUcG0klEfjA
        otlPbe93OB7tLS/mutoT9xXZIfW1tYM5CzEZFqh0SzGE1hpuKwGB2/zf28WIBw==
        -----END CERTIFICATE-----
        """
        let decoded = try CertDecoderLogic.decode(pem)
        // DC 与 UID 是 RFC 4514 登记的属性短名
        XCTAssertEqual(decoded.value(for: "Subject"), "DC=com, DC=example, UID=u1, CN=测试")
        XCTAssertEqual(decoded.value(for: "Issuer"), "DC=com, DC=example, UID=u1, CN=测试")
        XCTAssertEqual(decoded.serialNumber, "1234")
        XCTAssertEqual(decoded.value(for: "Not Before"), "1999-12-31T23:59:59Z")
        XCTAssertEqual(decoded.value(for: "Not After"), "9999-12-31T23:59:59Z")
        XCTAssertEqual(decoded.value(for: "Signature Algorithm"), "Ed25519 (1.3.101.112)")
        XCTAssertEqual(decoded.value(for: "Subject Alternative Name"), "DNS Name: a.example.com\nIP Address: 10.0.0.1")
        // CRLF 换行的 PEM 结果相同
        XCTAssertEqual(try CertDecoderLogic.decode(pem.replacingOccurrences(of: "\n", with: "\r\n")), decoded)
    }
}
