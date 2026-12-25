import XCTest
@testable import DevTools

final class JWTTests: XCTestCase {

    /// jwt.io 示例令牌：HS256 + secret "your-256-bit-secret"。
    private let ioToken = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
    private let ioPayloadSegment = "eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ"
    private let ioHeaderSegment = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9"

    // MARK: - 辅助

    private func makeToken(
        header: String,
        payload: String,
        algorithm: String? = nil,
        secret: String? = nil
    ) throws -> String {
        let h = JWTLogic.base64URLEncode(Data(header.utf8))
        let p = JWTLogic.base64URLEncode(Data(payload.utf8))
        let signingInput = "\(h).\(p)"
        if let algorithm, let secret {
            let signature = try JWTLogic.hmacSignature(
                signingInput: signingInput,
                secret: secret,
                algorithm: algorithm
            )
            return "\(signingInput).\(signature)"
        }
        return "\(signingInput)."
    }

    // MARK: - 测试

    func testDecodeKnownVector() throws {
        let decoded = try JWTLogic.decode(ioToken, now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(decoded.algorithm, "HS256")
        XCTAssertEqual(decoded.type, "JWT")
        XCTAssertTrue(decoded.headerJSON.contains("\"alg\": \"HS256\""))
        XCTAssertTrue(decoded.headerJSON.contains("\"typ\": \"JWT\""))
        XCTAssertTrue(decoded.payloadJSON.contains("\"sub\": \"1234567890\""))
        XCTAssertTrue(decoded.payloadJSON.contains("\"name\": \"John Doe\""))
        XCTAssertEqual(decoded.signature, "SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c")
        XCTAssertEqual(decoded.signingInput, "\(ioHeaderSegment).\(ioPayloadSegment)")
        XCTAssertEqual(decoded.claims.iat, Date(timeIntervalSince1970: 1_516_239_022))
        XCTAssertEqual(decoded.claims.iatISO8601, "2018-01-18T01:30:22Z")
        XCTAssertNil(decoded.claims.exp)
        XCTAssertNil(decoded.claims.expISO8601)
        XCTAssertNil(decoded.claims.nbf)
        XCTAssertFalse(decoded.claims.isExpired)
        XCTAssertFalse(decoded.claims.isNotYetValid)
    }

    func testTimeClaimsAndExpiryInjection() throws {
        let payload = "{\"exp\":1800000000,\"iat\":1700000000,\"nbf\":1700003600}"
        let token = try makeToken(
            header: "{\"alg\":\"HS256\",\"typ\":\"JWT\"}",
            payload: payload,
            algorithm: "HS256",
            secret: "time-secret"
        )

        // now = iat：未过期，但尚未到 nbf
        let atIat = try JWTLogic.decode(token, now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(atIat.claims.expISO8601, "2027-01-15T08:00:00Z")
        XCTAssertEqual(atIat.claims.iatISO8601, "2023-11-14T22:13:20Z")
        XCTAssertEqual(atIat.claims.nbfISO8601, "2023-11-14T23:13:20Z")
        XCTAssertFalse(atIat.claims.isExpired)
        XCTAssertTrue(atIat.claims.isNotYetValid)

        // now = nbf：恰好到达生效时间，不再算 not-yet-valid
        let atNbf = try JWTLogic.decode(token, now: Date(timeIntervalSince1970: 1_700_003_600))
        XCTAssertFalse(atNbf.claims.isNotYetValid)
        XCTAssertFalse(atNbf.claims.isExpired)

        // now = exp - 1：仍有效
        let justBeforeExp = try JWTLogic.decode(token, now: Date(timeIntervalSince1970: 1_799_999_999))
        XCTAssertFalse(justBeforeExp.claims.isExpired)

        // now = exp：按 now >= exp 判定为已过期
        let atExp = try JWTLogic.decode(token, now: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertTrue(atExp.claims.isExpired)
        XCTAssertFalse(atExp.claims.isNotYetValid)

        let afterExp = try JWTLogic.decode(token, now: Date(timeIntervalSince1970: 1_800_000_001))
        XCTAssertTrue(afterExp.claims.isExpired)

        // 无 exp/nbf 的令牌永不判过期或未生效
        let noTime = try makeToken(header: "{\"alg\":\"HS256\"}", payload: "{\"sub\":\"x\"}")
        let decodedNoTime = try JWTLogic.decode(noTime, now: Date(timeIntervalSince1970: 4_000_000_000))
        XCTAssertFalse(decodedNoTime.claims.isExpired)
        XCTAssertFalse(decodedNoTime.claims.isNotYetValid)
    }

    func testBase64URLPaddingTolerance() {
        let data = Data("{\"a\":1}".utf8)
        let encoded = JWTLogic.base64URLEncode(data)
        XCTAssertEqual(encoded, "eyJhIjoxfQ")
        XCTAssertEqual(JWTLogic.base64URLDecode(encoded), data)
        XCTAssertEqual(JWTLogic.base64URLDecode(encoded + "="), data)
        XCTAssertEqual(JWTLogic.base64URLDecode(encoded + "=="), data)
        XCTAssertEqual(JWTLogic.base64URLDecode("  \(encoded)==\n"), data)
        XCTAssertNil(JWTLogic.base64URLDecode(""))
        XCTAssertNil(JWTLogic.base64URLDecode("="))
        XCTAssertNil(JWTLogic.base64URLDecode("a"))
        XCTAssertNil(JWTLogic.base64URLDecode("****"))
        XCTAssertNil(JWTLogic.base64URLDecode("abcde"))
        XCTAssertNil(JWTLogic.base64URLDecode("eyJh Ijox\nfQ"), "段内空白仍视为格式错误")

        // 完整令牌的 payload 段带多余 "==" 仍能解码
        let paddedToken = "\(ioHeaderSegment).\(ioPayloadSegment)==.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
        XCTAssertNoThrow(try JWTLogic.decode(paddedToken))
        let decoded = try? JWTLogic.decode(paddedToken)
        XCTAssertEqual(decoded?.claims.iatISO8601, "2018-01-18T01:30:22Z")
        XCTAssertEqual(decoded?.signature, "SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c")

        // 签名段带 "=" 填充也能验签成功
        let paddedSignatureToken = "\(ioToken)="
        XCTAssertEqual(try? JWTLogic.verifyHMAC(paddedSignatureToken, secret: "your-256-bit-secret").outcome, .valid)
    }

    func testVerifyHS256KnownVectorAndTamper() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let valid = try JWTLogic.verifyHMAC(ioToken, secret: "your-256-bit-secret", now: now)
        XCTAssertEqual(valid.outcome, .valid)
        XCTAssertTrue(valid.isValid)
        XCTAssertEqual(valid.algorithm, "HS256")
        XCTAssertEqual(valid.message, "签名有效")
        XCTAssertEqual(valid.decoded.algorithm, "HS256")

        let wrongSecret = try JWTLogic.verifyHMAC(ioToken, secret: "wrong-secret", now: now)
        XCTAssertEqual(wrongSecret.outcome, .invalidSignature)
        XCTAssertFalse(wrongSecret.isValid)
        XCTAssertEqual(wrongSecret.message, "签名无效")

        // 篡改 payload
        let tamperedPayload = ioToken.replacingOccurrences(
            of: ioPayloadSegment,
            with: "eyJzdWIiOiJhZG1pbiJ9"
        )
        let tamperedResult = try JWTLogic.verifyHMAC(tamperedPayload, secret: "your-256-bit-secret", now: now)
        XCTAssertEqual(tamperedResult.outcome, .invalidSignature)
        XCTAssertEqual(tamperedResult.decoded.payloadJSON.contains("\"admin\""), true)

        // 篡改签名
        let tamperedSignature = try JWTLogic.verifyHMAC(
            "\(ioHeaderSegment).\(ioPayloadSegment).AAAA",
            secret: "your-256-bit-secret",
            now: now
        )
        XCTAssertEqual(tamperedSignature.outcome, .invalidSignature)

        // 空签名段
        let unsignedHS256 = try JWTLogic.verifyHMAC(
            "\(ioHeaderSegment).\(ioPayloadSegment).",
            secret: "your-256-bit-secret",
            now: now
        )
        XCTAssertEqual(unsignedHS256.outcome, .invalidSignature)
        XCTAssertFalse(unsignedHS256.isValid)
    }

    func testVerifyHS384AndHS512() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let payload = "{\"sub\":\"user-1\",\"exp\":1800000000}"

        let token384 = try makeToken(
            header: "{\"alg\":\"HS384\",\"typ\":\"JWT\"}",
            payload: payload,
            algorithm: "HS384",
            secret: "top-secret"
        )
        let result384 = try JWTLogic.verifyHMAC(token384, secret: "top-secret", now: now)
        XCTAssertEqual(result384.outcome, .valid)
        XCTAssertTrue(result384.isValid)
        XCTAssertEqual(result384.algorithm, "HS384")
        XCTAssertEqual(result384.decoded.algorithm, "HS384")
        XCTAssertEqual(try JWTLogic.verifyHMAC(token384, secret: "nope", now: now).outcome, .invalidSignature)

        let token512 = try makeToken(
            header: "{\"alg\":\"HS512\"}",
            payload: payload,
            algorithm: "HS512",
            secret: "top-secret"
        )
        let result512 = try JWTLogic.verifyHMAC(token512, secret: "top-secret", now: now)
        XCTAssertEqual(result512.outcome, .valid)
        XCTAssertEqual(result512.algorithm, "HS512")
        XCTAssertEqual(try JWTLogic.verifyHMAC(token512, secret: "nope", now: now).outcome, .invalidSignature)

        // 用 HS384 签出的签名拿去当 HS256 校验应失败
        let crossAlgorithm = try JWTLogic.verifyHMAC(token384, secret: "top-secret", now: now)
        XCTAssertEqual(crossAlgorithm.algorithm, "HS384")
        let signature384 = try XCTUnwrap(token384.split(separator: ".").last.map(String.init))
        let header256 = JWTLogic.base64URLEncode(Data("{\"alg\":\"HS256\"}".utf8))
        let payloadSegment = try XCTUnwrap(token384.split(separator: ".").dropFirst().first.map(String.init))
        let forged = "\(header256).\(payloadSegment).\(signature384)"
        XCTAssertEqual(try JWTLogic.verifyHMAC(forged, secret: "top-secret", now: now).outcome, .invalidSignature)

        // RFC 7515：算法名区分大小写
        let lowerHeaderToken = try makeToken(
            header: "{\"alg\":\"hs256\"}",
            payload: payload,
            algorithm: "HS256",
            secret: "top-secret"
        )
        XCTAssertEqual(
            try JWTLogic.verifyHMAC(lowerHeaderToken, secret: "top-secret", now: now).outcome,
            .unsupportedAlgorithm("hs256")
        )

        XCTAssertThrowsError(try JWTLogic.hmacSignature(signingInput: "a.b", secret: "s", algorithm: "MD5")) { error in
            XCTAssertEqual(error as? JWTError, .unsupportedAlgorithm("MD5"))
        }
        XCTAssertEqual(JWTLogic.hmacAlgorithms, ["HS256", "HS384", "HS512"])
    }

    func testAlgNoneIsNotAValidSignature() throws {
        let token = try makeToken(
            header: "{\"alg\":\"none\",\"typ\":\"JWT\"}",
            payload: "{\"sub\":\"none\"}"
        )
        XCTAssertTrue(token.hasSuffix("."))
        let decoded = try JWTLogic.decode(token)
        XCTAssertEqual(decoded.algorithm, "none")
        XCTAssertEqual(decoded.signature, "")

        let result = try JWTLogic.verifyHMAC(token, secret: "anything", now: Date())
        XCTAssertEqual(result.outcome, .unsigned)
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.algorithm, "none")
        XCTAssertTrue(result.message.contains("alg=none"))

        // 即使强行把第三段带上伪造签名，alg=none 仍判定为未签名
        let forgedNone = try JWTLogic.verifyHMAC(token + "AAAA", secret: "anything", now: Date())
        XCTAssertEqual(forgedNone.outcome, .unsigned)
        XCTAssertFalse(forgedNone.isValid)

        // alg 为 "NONE" 大小写变体同样不算有效签名
        let upperNone = try makeToken(header: "{\"alg\":\"NONE\"}", payload: "{\"sub\":\"none\"}")
        XCTAssertEqual(try JWTLogic.verifyHMAC(upperNone, secret: "s").outcome, .unsigned)
    }

    func testUnsupportedAndMissingAlgorithm() throws {
        let rs256 = try makeToken(
            header: "{\"alg\":\"RS256\",\"typ\":\"JWT\"}",
            payload: "{\"sub\":\"x\"}",
            algorithm: "HS256",
            secret: "s"
        )
        let rsResult = try JWTLogic.verifyHMAC(rs256, secret: "s")
        XCTAssertEqual(rsResult.outcome, .unsupportedAlgorithm("RS256"))
        XCTAssertFalse(rsResult.isValid)
        XCTAssertEqual(rsResult.algorithm, "RS256")
        XCTAssertTrue(rsResult.message.contains("RS256"))

        let noAlg = try makeToken(header: "{\"typ\":\"JWT\"}", payload: "{\"sub\":\"x\"}")
        let noAlgResult = try JWTLogic.verifyHMAC(noAlg, secret: "s")
        XCTAssertEqual(noAlgResult.outcome, .missingAlgorithm)
        XCTAssertFalse(noAlgResult.isValid)
        XCTAssertNil(noAlgResult.algorithm)

        let emptyAlg = try makeToken(header: "{\"alg\":\"\"}", payload: "{\"sub\":\"x\"}")
        let emptyAlgResult = try JWTLogic.verifyHMAC(emptyAlg, secret: "s")
        XCTAssertEqual(emptyAlgResult.outcome, .missingAlgorithm)
        XCTAssertFalse(emptyAlgResult.isValid)

        // 非字符串 alg 视为缺失
        let nonStringAlg = try makeToken(header: "{\"alg\":123}", payload: "{\"sub\":\"x\"}")
        XCTAssertEqual(try JWTLogic.verifyHMAC(nonStringAlg, secret: "s").outcome, .missingAlgorithm)
    }

    func testMalformedTokensThrow() {
        XCTAssertThrowsError(try JWTLogic.decode("")) { error in
            XCTAssertEqual(error as? JWTError, .emptyInput)
        }
        XCTAssertThrowsError(try JWTLogic.decode("   \n\t ")) { error in
            XCTAssertEqual(error as? JWTError, .emptyInput)
        }

        for bad in ["abc", "a.b", "a.b.c.d", "a.", ".b.c"] {
            XCTAssertThrowsError(try JWTLogic.decode(bad), "应拒绝：\(bad)") { error in
                guard let jwtError = error as? JWTError, case .malformedToken = jwtError else {
                    return XCTFail("\(bad) 应抛 malformedToken，实际：\(error)")
                }
            }
        }

        // header 含非法 Base64URL 字符
        let validPayload = JWTLogic.base64URLEncode(Data("{\"sub\":\"x\"}".utf8))
        XCTAssertThrowsError(try JWTLogic.decode("$.\(validPayload).sig")) { error in
            guard let jwtError = error as? JWTError, case .invalidBase64URL = jwtError else {
                return XCTFail("应抛 invalidBase64URL，实际：\(error)")
            }
        }
        // payload 为 1 个字符（mod 4 == 1 非法）
        let validHeader = JWTLogic.base64URLEncode(Data("{\"alg\":\"HS256\"}".utf8))
        XCTAssertThrowsError(try JWTLogic.decode("\(validHeader).a.sig")) { error in
            guard let jwtError = error as? JWTError, case .invalidBase64URL = jwtError else {
                return XCTFail("应抛 invalidBase64URL，实际：\(error)")
            }
        }

        // 非 JSON / JSON 数组均视为无效 JSON 对象
        let notJSON = JWTLogic.base64URLEncode(Data("not-json".utf8))
        let arrayJSON = JWTLogic.base64URLEncode(Data("[1,2,3]".utf8))
        for token in ["\(validHeader).\(notJSON).sig", "\(notJSON).\(validHeader).sig", "\(arrayJSON).\(validHeader).sig", "\(validHeader).\(arrayJSON).sig"] {
            XCTAssertThrowsError(try JWTLogic.decode(token)) { error in
                guard let jwtError = error as? JWTError, case .invalidJSON = jwtError else {
                    return XCTFail("应抛 invalidJSON，实际：\(error)")
                }
            }
        }

        // verifyHMAC 同样对 malformed 抛错
        XCTAssertThrowsError(try JWTLogic.verifyHMAC("not-a-jwt", secret: "s"))
        XCTAssertThrowsError(try JWTLogic.verifyHMAC("", secret: "s")) { error in
            XCTAssertEqual(error as? JWTError, .emptyInput)
        }
    }

    func testBearerPrefixAndWhitespace() throws {
        let withBearer = try JWTLogic.decode("Bearer \(ioToken)")
        XCTAssertEqual(withBearer.algorithm, "HS256")
        XCTAssertEqual(withBearer.signature, "SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c")

        let lowerBearer = try JWTLogic.decode("bearer \(ioToken)")
        XCTAssertEqual(lowerBearer.signingInput, withBearer.signingInput)

        let padded = try JWTLogic.decode("\n  Bearer   \(ioToken)  \n")
        XCTAssertEqual(padded.signingInput, withBearer.signingInput)

        let verified = try JWTLogic.verifyHMAC("Bearer \(ioToken)", secret: "your-256-bit-secret")
        XCTAssertEqual(verified.outcome, .valid)

        // 仅 "Bearer " 前缀没有令牌正文：去空白后只剩一段 "Bearer" → malformedToken
        XCTAssertThrowsError(try JWTLogic.decode("Bearer ")) { error in
            guard let jwtError = error as? JWTError, case .malformedToken = jwtError else {
                return XCTFail("应抛 malformedToken，实际：\(error)")
            }
        }
    }

    func testValidSignatureWithTimeWarnings() throws {
        let header = "{\"alg\":\"HS256\",\"typ\":\"JWT\"}"
        let payload = "{\"exp\":1800000000,\"nbf\":1700003600}"
        let token = try makeToken(header: header, payload: payload, algorithm: "HS256", secret: "s")

        let expired = try JWTLogic.verifyHMAC(token, secret: "s", now: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(expired.outcome, .valid)
        XCTAssertTrue(expired.isValid)
        XCTAssertTrue(expired.decoded.claims.isExpired)
        XCTAssertEqual(expired.message, "签名有效，但令牌已过期")

        let notYetValid = try JWTLogic.verifyHMAC(token, secret: "s", now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(notYetValid.outcome, .valid)
        XCTAssertTrue(notYetValid.isValid)
        XCTAssertTrue(notYetValid.decoded.claims.isNotYetValid)
        XCTAssertEqual(notYetValid.message, "签名有效，但令牌尚未生效 (nbf)")

        let active = try JWTLogic.verifyHMAC(token, secret: "s", now: Date(timeIntervalSince1970: 1_750_000_000))
        XCTAssertEqual(active.message, "签名有效")
    }

    func testVerificationStatus() throws {
        func status(_ token: String, secret: String, at seconds: TimeInterval = 1_750_000_000) throws -> JWTVerificationStatus {
            try JWTLogic.verifyHMAC(token, secret: secret, now: Date(timeIntervalSince1970: seconds))
                .status(secret: secret)
        }
        let token = try makeToken(
            header: "{\"alg\":\"HS256\"}",
            payload: "{\"exp\":1800000000,\"nbf\":1700003600}",
            algorithm: "HS256",
            secret: "s"
        )

        XCTAssertEqual(try status(token, secret: "s"), .valid(message: "签名有效"))
        XCTAssertEqual(try status(token, secret: "wrong"), .problem(message: "签名无效"))

        // 签名有效但不在有效期内，不算有效
        XCTAssertEqual(try status(token, secret: "s", at: 1_800_000_000), .problem(message: "签名有效，但令牌已过期"))
        XCTAssertEqual(try status(token, secret: "s", at: 1_700_000_000), .problem(message: "签名有效，但令牌尚未生效 (nbf)"))

        // 没有密钥时，HMAC 算法提示输入密钥，优先于其他结果；alg 区分大小写
        XCTAssertEqual(try status(token, secret: ""), .needsSecret)
        XCTAssertEqual(try status(token, secret: "", at: 1_800_000_000), .needsSecret)
        let lowercased = try makeToken(header: "{\"alg\":\"hs512\"}", payload: "{}")
        XCTAssertEqual(try status(lowercased, secret: ""), .problem(message: "不支持的 HMAC 算法：hs512"))
        XCTAssertEqual(JWTVerificationStatus.needsSecret.message, "输入 HMAC 密钥以校验签名")

        // 非 HMAC 算法与密钥无关，没有密钥也直接给出问题
        let none = try makeToken(header: "{\"alg\":\"none\"}", payload: "{}")
        XCTAssertEqual(try status(none, secret: "").message, "alg=none：未签名，不视为有效签名")
        let rs256 = try makeToken(header: "{\"alg\":\"RS256\"}", payload: "{}")
        XCTAssertEqual(try status(rs256, secret: ""), .problem(message: "不支持的 HMAC 算法：RS256"))
        let missing = try makeToken(header: "{}", payload: "{}")
        XCTAssertEqual(try status(missing, secret: ""), .problem(message: "缺少 alg 字段"))
    }

    func testToolMetadata() {
        let tool = JWTTool.tool
        XCTAssertEqual(tool.id, "jwt")
        XCTAssertEqual(tool.name, "JWT 调试器")
        XCTAssertEqual(tool.subtitle, "解码并校验 JWT 令牌，支持 HMAC 签名与过期检查")
        XCTAssertEqual(tool.icon, "key.horizontal")
        XCTAssertEqual(tool.category, .inspector)
        XCTAssertEqual(tool.keywords, ["JWT", "Debugger", "JSON Web Token", "签名", "令牌"])
    }

    func testVerifyTokensSignedByReference() throws {
        // 由 python3 hmac 签出，密钥与声明含非 ASCII
        let hs384 = "eyJhbGciOiJIUzM4NCIsInR5cCI6IkpXVCJ9.eyJzdWIiOiLnlKjmiLciLCJwcmljZSI6My4xNH0.I7H0pHtcw_ISzlccp0mZ0FR57i_stuZ9AdJuiY1iWukq8fZ3f-SARwvIupj7zJ6T"
        let hs512 = "eyJhbGciOiJIUzUxMiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiLnlKjmiLciLCJwcmljZSI6My4xNH0.3pf13OCsyDQD86rBAU8ejDhnbqowsrkZrAUUKZK2LH8PesElMDUlMaX5dLGnFTJ7PEkHw-_XcV1kQbsQ-JYoOw"
        for token in [hs384, hs512] {
            XCTAssertEqual(try JWTLogic.verifyHMAC(token, secret: "密钥").outcome, .valid)
            XCTAssertEqual(try JWTLogic.verifyHMAC(token, secret: "密钥 ").outcome, .invalidSignature)
            XCTAssertEqual(try JWTLogic.verifyHMAC(String(token.dropLast(4)), secret: "密钥").outcome, .invalidSignature)
        }
    }

    func testPayloadKeepsKeyOrderAndNumbersAsWritten() throws {
        let payload = "{\"z\":1.0,\"a\":3.14,\"b\":[1.1,{\"c\":99.99}],\"d\":-0.1,\"e\":1234567890.123,\"f\":0.30000000000000004,\"g\":12345678901234567890,\"h\":true,\"i\":null}"
        let decoded = try JWTLogic.decode(makeToken(header: "{\"alg\":\"none\"}", payload: payload))
        let compact = decoded.payloadJSON.filter { !$0.isWhitespace }
        XCTAssertEqual(compact, payload)
    }

    func testDeepPayloadOnSmallStack() throws {
        let nested = String(repeating: "[", count: 1500) + String(repeating: "]", count: 1500)
        let parts = [#"{"alg":"none"}"#, #"{"a":\#(nested)}"#].map { JWTLogic.base64URLEncode(Data($0.utf8)) }
        let decoded = try onSmallStack { try JWTLogic.decode(parts.joined(separator: ".") + ".") }
        XCTAssertEqual(decoded.payloadJSON.filter { $0 == "[" }.count, 1500)
    }
}
