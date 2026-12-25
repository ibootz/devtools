import Foundation
import CoreFoundation
import CryptoKit

/// JWT 解码与校验错误。
enum JWTError: Error, LocalizedError, Equatable {
    case emptyInput
    case malformedToken(String)
    case invalidBase64URL(String)
    case invalidJSON(String)
    case unsupportedAlgorithm(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "请输入 JWT 令牌"
        case .malformedToken(let reason):
            return "JWT 格式错误：\(reason)"
        case .invalidBase64URL(let part):
            return "\(part) 不是有效的 Base64URL 编码"
        case .invalidJSON(let part):
            return "\(part) 不是有效的 JSON 对象"
        case .unsupportedAlgorithm(let algorithm):
            return "不支持的签名算法：\(algorithm)"
        }
    }
}

/// JWT 中与时间相关的声明（exp / iat / nbf）。
struct JWTClaims: Equatable {
    let exp: Date?
    let iat: Date?
    let nbf: Date?
    let expISO8601: String?
    let iatISO8601: String?
    let nbfISO8601: String?
    let isExpired: Bool
    let isNotYetValid: Bool
}

/// 解码后的 JWT。
struct JWTDecoded: Equatable {
    /// 格式化后的 Header JSON 文本。
    let headerJSON: String
    /// 格式化后的 Payload JSON 文本。
    let payloadJSON: String
    /// 令牌第三段（Base64URL 签名原文，alg=none 时为空）。
    let signature: String
    /// Header 中的 alg 字段（缺失或非字符串时为 nil）。
    let algorithm: String?
    /// Header 中的 typ 字段（缺失或非字符串时为 nil）。
    let type: String?
    /// 时间声明与过期判定。
    let claims: JWTClaims
    /// 签名输入：`header.payload`（保留原始 Base64URL 文本）。
    let signingInput: String
}

/// HMAC 验签结果分类。
enum JWTVerificationOutcome: Equatable {
    case valid
    case invalidSignature
    case unsigned
    case missingAlgorithm
    case unsupportedAlgorithm(String)

    var isValid: Bool {
        if case .valid = self { return true }
        return false
    }
}

/// HMAC 验签结果。
struct JWTVerificationResult: Equatable {
    let algorithm: String?
    let outcome: JWTVerificationOutcome
    let decoded: JWTDecoded

    var isValid: Bool { outcome.isValid }

    var message: String {
        switch outcome {
        case .valid:
            if decoded.claims.isExpired { return "签名有效，但令牌已过期" }
            if decoded.claims.isNotYetValid { return "签名有效，但令牌尚未生效 (nbf)" }
            return "签名有效"
        case .invalidSignature:
            return "签名无效"
        case .unsigned:
            return "alg=none：未签名，不视为有效签名"
        case .missingAlgorithm:
            return "缺少 alg 字段"
        case .unsupportedAlgorithm(let algorithm):
            return "不支持的 HMAC 算法：\(algorithm)"
        }
    }

    /// 综合密钥、签名与时间声明得出的展示状态。`secret` 为验签时使用的密钥。
    func status(secret: String) -> JWTVerificationStatus {
        if secret.isEmpty && (algorithm?.uppercased().hasPrefix("HS") ?? false) {
            return .needsSecret
        }
        if isValid && !decoded.claims.isExpired && !decoded.claims.isNotYetValid {
            return .valid(message: message)
        }
        return .problem(message: message)
    }
}

/// 验签结果的展示状态。
enum JWTVerificationStatus: Equatable {
    /// HMAC 算法但尚未输入密钥。
    case needsSecret
    /// 签名有效且在有效期内。
    case valid(message: String)
    /// 签名或算法有问题，或签名有效但不在有效期内。
    case problem(message: String)

    var message: String {
        switch self {
        case .needsSecret: return "输入 HMAC 密钥以校验签名"
        case .valid(let message), .problem(let message): return message
        }
    }
}

/// 纯函数：JWT 解码、时间声明解析与 HMAC 验签。
enum JWTLogic {

    /// 支持的 HMAC 算法（规范写法）。
    static let hmacAlgorithms = ["HS256", "HS384", "HS512"]

    // MARK: - Base64URL

    /// Base64URL 解码，容忍缺失或多余的尾部 `=` 填充。
    static func base64URLDecode(_ input: String) -> Data? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        // 令牌段内不允许空白：签名按原文计算，放行只会把格式错误变成「签名无效」。
        guard !text.contains(where: \.isWhitespace),
              let data = try? Base64Decoding.decode(text, allowsExcessPadding: true),
              !data.isEmpty else { return nil }
        return data
    }

    /// Base64URL 编码（无 `=` 填充）。
    static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: - 解码

    /// 解码 JWT 的 header / payload / signature，并解析 exp / iat / nbf。
    /// - Parameters:
    ///   - token: 完整 JWT，可带 `Bearer ` 前缀与首尾空白。
    ///   - now: 用于过期判定的当前时间，测试可注入。
    static func decode(_ token: String, now: Date = Date()) throws -> JWTDecoded {
        let text = sanitize(token)
        guard !text.isEmpty else { throw JWTError.emptyInput }

        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 else {
            throw JWTError.malformedToken("JWT 应由 header.payload.signature 三段组成，实际为 \(parts.count) 段")
        }
        guard !parts[0].isEmpty else { throw JWTError.malformedToken("header 段为空") }
        guard !parts[1].isEmpty else { throw JWTError.malformedToken("payload 段为空") }

        guard let headerData = base64URLDecode(parts[0]) else {
            throw JWTError.invalidBase64URL("Header")
        }
        guard let payloadData = base64URLDecode(parts[1]) else {
            throw JWTError.invalidBase64URL("Payload")
        }

        let headerObject = try parseJSONObject(headerData, part: "Header")
        let payloadObject = try parseJSONObject(payloadData, part: "Payload")

        guard let headerJSON = prettyJSON(headerObject) else {
            throw JWTError.invalidJSON("Header")
        }
        guard let payloadJSON = prettyJSON(payloadObject) else {
            throw JWTError.invalidJSON("Payload")
        }

        let algorithm = headerObject["alg"] as? String
        let type = headerObject["typ"] as? String

        let exp = numericDate(payloadObject["exp"])
        let iat = numericDate(payloadObject["iat"])
        let nbf = numericDate(payloadObject["nbf"])
        let claims = JWTClaims(
            exp: exp,
            iat: iat,
            nbf: nbf,
            expISO8601: exp.map(iso8601String(from:)),
            iatISO8601: iat.map(iso8601String(from:)),
            nbfISO8601: nbf.map(iso8601String(from:)),
            isExpired: exp.map { now >= $0 } ?? false,
            isNotYetValid: nbf.map { now < $0 } ?? false
        )

        return JWTDecoded(
            headerJSON: headerJSON,
            payloadJSON: payloadJSON,
            signature: parts[2],
            algorithm: algorithm,
            type: type,
            claims: claims,
            signingInput: "\(parts[0]).\(parts[1])"
        )
    }

    // MARK: - HMAC 校验

    /// 使用 HMAC 密钥校验 JWT 签名（HS256 / HS384 / HS512）。
    /// alg=none 返回 `.unsigned`（不视为有效签名）；非 HMAC 算法返回 `.unsupportedAlgorithm`。
    static func verifyHMAC(_ token: String, secret: String, now: Date = Date()) throws -> JWTVerificationResult {
        let decoded = try decode(token, now: now)

        guard let algorithm = decoded.algorithm, !algorithm.isEmpty else {
            return JWTVerificationResult(algorithm: nil, outcome: .missingAlgorithm, decoded: decoded)
        }
        if algorithm.lowercased() == "none" {
            return JWTVerificationResult(algorithm: algorithm, outcome: .unsigned, decoded: decoded)
        }
        guard let canonical = canonicalHMACAlgorithm(algorithm) else {
            return JWTVerificationResult(
                algorithm: algorithm,
                outcome: .unsupportedAlgorithm(algorithm),
                decoded: decoded
            )
        }
        guard let signatureData = base64URLDecode(decoded.signature), !signatureData.isEmpty else {
            return JWTVerificationResult(algorithm: canonical, outcome: .invalidSignature, decoded: decoded)
        }

        let key = SymmetricKey(data: Data(secret.utf8))
        let message = Data(decoded.signingInput.utf8)
        let isValid: Bool
        switch canonical {
        case "HS256":
            isValid = HMAC<SHA256>.isValidAuthenticationCode(signatureData, authenticating: message, using: key)
        case "HS384":
            isValid = HMAC<SHA384>.isValidAuthenticationCode(signatureData, authenticating: message, using: key)
        default:
            isValid = HMAC<SHA512>.isValidAuthenticationCode(signatureData, authenticating: message, using: key)
        }
        return JWTVerificationResult(
            algorithm: canonical,
            outcome: isValid ? .valid : .invalidSignature,
            decoded: decoded
        )
    }

    /// 计算 HMAC 签名并返回 Base64URL 字符串（供测试与签名演示使用）。
    static func hmacSignature(signingInput: String, secret: String, algorithm: String) throws -> String {
        guard let canonical = canonicalHMACAlgorithm(algorithm) else {
            throw JWTError.unsupportedAlgorithm(algorithm)
        }
        let key = SymmetricKey(data: Data(secret.utf8))
        let message = Data(signingInput.utf8)
        let code: Data
        switch canonical {
        case "HS256":
            code = Data(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case "HS384":
            code = Data(HMAC<SHA384>.authenticationCode(for: message, using: key))
        default:
            code = Data(HMAC<SHA512>.authenticationCode(for: message, using: key))
        }
        return base64URLEncode(code)
    }

    // MARK: - 时间格式

    /// 把 Date 格式化为 UTC 的 ISO 8601 字符串（整秒不带小数，含小数时保留）。
    static func iso8601String(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let seconds = date.timeIntervalSince1970
        if seconds != seconds.rounded() {
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        } else {
            formatter.formatOptions = [.withInternetDateTime]
        }
        return formatter.string(from: date)
    }

    // MARK: - 内部工具

    private static func sanitize(_ token: String) -> String {
        var text = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("bearer ") {
            text = String(text.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private static func canonicalHMACAlgorithm(_ algorithm: String) -> String? {
        hmacAlgorithms.first { $0.caseInsensitiveCompare(algorithm) == .orderedSame }
    }

    private static func parseJSONObject(_ data: Data, part: String) throws -> [String: Any] {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw JWTError.invalidJSON(part)
        }
        guard let dictionary = object as? [String: Any] else {
            throw JWTError.invalidJSON(part)
        }
        return dictionary
    }

    private static func prettyJSON(_ object: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(
                withJSONObject: shortestDecimals(object),
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              ) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// JSONSerialization 把 3.14 写成 3.1400000000000001；换成能还原同一数值的最短十进制再输出。
    private static func shortestDecimals(_ value: Any) -> Any {
        if let dictionary = value as? [String: Any] {
            return dictionary.mapValues(shortestDecimals)
        }
        if let array = value as? [Any] {
            return array.map(shortestDecimals)
        }
        guard let number = value as? NSNumber, !(number is NSDecimalNumber), CFNumberIsFloatType(number) else {
            return value
        }
        let double = number.doubleValue
        guard double != double.rounded() else { return value }
        let decimal = NSDecimalNumber(string: "\(double)", locale: Locale(identifier: "en_US_POSIX"))
        return Double(decimal.stringValue) == double ? decimal : value
    }

    /// JWT NumericDate：JSON 数字（秒，可含小数）；布尔值不算数字。
    private static func numericDate(_ value: Any?) -> Date? {
        guard let number = value as? NSNumber else { return nil }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
        let seconds = number.doubleValue
        guard seconds.isFinite else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
}
