import Foundation
import CoreFoundation
import Security

/// 证书解码错误。
enum CertDecoderError: Error, LocalizedError, Equatable {
    case emptyInput
    case invalidPEM(String)
    case invalidCertificate(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "请输入 PEM 或 DER 格式的证书"
        case .invalidPEM(let reason):
            return "PEM 格式错误：\(reason)"
        case .invalidCertificate(let reason):
            return "无法解析证书：\(reason)"
        }
    }
}

/// 证书中的一项可读字段。
struct CertificateField: Equatable {
    let label: String
    let value: String
}

/// 解码后的证书信息。
struct DecodedCertificate: Equatable {
    /// SecCertificateCopySubjectSummary 返回的主题摘要（通常为 CN）。
    let subjectSummary: String
    /// 序列号（大写十六进制，无分隔符）。
    let serialNumber: String
    let fields: [CertificateField]
    /// 完整可读文本。
    let text: String

    func value(for label: String) -> String? {
        fields.first { $0.label == label }?.value
    }
}

/// 纯函数：X.509 证书解码（PEM / DER → 可读文本）。
enum CertDecoderLogic {

    static let beginMarker = "-----BEGIN CERTIFICATE-----"
    static let endMarker = "-----END CERTIFICATE-----"

    // MARK: - 入口

    /// 解码 PEM 或 DER（文本形式，含裸 Base64）证书，多证书 PEM 取第一个。
    static func decode(_ input: String) throws -> DecodedCertificate {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CertDecoderError.emptyInput }

        if trimmed.contains(beginMarker) {
            guard let der = extractFirstPEMCertificate(from: trimmed) else {
                throw CertDecoderError.invalidPEM("无法从 PEM 中提取第一个证书块（缺少 END 标记或 Base64 无效）")
            }
            return try decode(der: der)
        }

        // 无 PEM 头时先按裸 Base64 尝试（DER 的 Base64 文本）。
        if let base64Data = try? Base64Decoding.decode(trimmed, allowsExcessPadding: true),
           let decoded = try? decode(der: base64Data) {
            return decoded
        }

        // 最后按原始字节当作 DER。
        return try decode(der: Data(trimmed.utf8))
    }

    /// 解码二进制 DER 证书。
    static func decode(der: Data) throws -> DecodedCertificate {
        guard !der.isEmpty else { throw CertDecoderError.emptyInput }
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            throw CertDecoderError.invalidCertificate("数据不是有效的 X.509 DER 证书")
        }
        return describe(certificate: certificate)
    }

    /// 只返回可读文本。
    static func decodeText(_ input: String) throws -> String {
        try decode(input).text
    }

    /// 只返回二进制 DER 对应的可读文本。
    static func decodeText(der: Data) throws -> String {
        try decode(der: der).text
    }

    /// 从 PEM 中提取第一个证书的 DER 数据；缺少 END 标记或 Base64 无效时返回 nil。
    static func extractFirstPEMCertificate(from input: String) -> Data? {
        guard let beginRange = input.range(of: beginMarker) else { return nil }
        let afterBegin = input[beginRange.upperBound...]
        guard let endRange = afterBegin.range(of: endMarker) else { return nil }
        let body = afterBegin[..<endRange.lowerBound]
        guard let der = try? Base64Decoding.decode(String(body), allowsExcessPadding: true),
              !der.isEmpty else { return nil }
        return der
    }

    // MARK: - 基于 Security 框架提取字段

    private struct FieldSpec {
        let key: CFString
        let label: String
        let style: Style
    }

    private enum Style {
        case distinguishedName
        case serialNumber
        case text
        case date
        case algorithm
        case subjectAltName
    }

    private static let specs: [FieldSpec] = [
        FieldSpec(key: kSecOIDX509V1SubjectName, label: "Subject", style: .distinguishedName),
        FieldSpec(key: kSecOIDX509V1IssuerName, label: "Issuer", style: .distinguishedName),
        FieldSpec(key: kSecOIDX509V1SerialNumber, label: "Serial Number", style: .serialNumber),
        FieldSpec(key: kSecOIDX509V1Version, label: "Version", style: .text),
        FieldSpec(key: kSecOIDX509V1ValidityNotBefore, label: "Not Before", style: .date),
        FieldSpec(key: kSecOIDX509V1ValidityNotAfter, label: "Not After", style: .date),
        FieldSpec(key: kSecOIDX509V1SubjectPublicKeyAlgorithm, label: "Public Key Algorithm", style: .algorithm),
        FieldSpec(key: kSecOIDX509V1SignatureAlgorithm, label: "Signature Algorithm", style: .algorithm),
        FieldSpec(key: kSecOIDSubjectAltName, label: "Subject Alternative Name", style: .subjectAltName),
    ]

    private static let dnShortLabels: [String: String] = [
        "2.5.4.3": "CN",
        "2.5.4.6": "C",
        "2.5.4.7": "L",
        "2.5.4.8": "ST",
        "2.5.4.9": "street",
        "2.5.4.10": "O",
        "2.5.4.11": "OU",
        "2.5.4.4": "SN",
        "2.5.4.5": "serialNumber",
        "2.5.4.12": "title",
        "1.2.840.113549.1.9.1": "emailAddress",
        "0.9.2342.19200300.100.1.1": "UID",
        "0.9.2342.19200300.100.1.25": "DC",
    ]

    private static let algorithmNames: [String: String] = [
        // 公钥算法
        "1.2.840.113549.1.1.1": "RSA",
        "1.2.840.113549.1.1.10": "RSASSA-PSS",
        "1.2.840.10045.2.1": "EC",
        "1.2.840.10040.4.1": "DSA",
        "1.3.101.112": "Ed25519",
        "1.3.101.113": "Ed448",
        // 签名算法
        "1.2.840.113549.1.1.5": "sha1WithRSAEncryption",
        "1.2.840.113549.1.1.11": "sha256WithRSAEncryption",
        "1.2.840.113549.1.1.12": "sha384WithRSAEncryption",
        "1.2.840.113549.1.1.13": "sha512WithRSAEncryption",
        "1.2.840.10045.4.3.2": "ecdsa-with-SHA256",
        "1.2.840.10045.4.3.3": "ecdsa-with-SHA384",
        "1.2.840.10045.4.3.4": "ecdsa-with-SHA512",
    ]

    private static func describe(certificate: SecCertificate) -> DecodedCertificate {
        let summaryRaw = SecCertificateCopySubjectSummary(certificate) as String?
        let summary = (summaryRaw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        var serial = copySerialNumber(certificate) ?? ""

        var values: [String: Any] = [:]
        var valuesError: Unmanaged<CFError>?
        let keys = specs.map { $0.key } as CFArray
        if let dictionary = SecCertificateCopyValues(certificate, keys, &valuesError) as? [String: Any] {
            values = dictionary
        }

        var fields: [CertificateField] = []
        if !summary.isEmpty {
            fields.append(CertificateField(label: "Subject Summary", value: summary))
        }

        for spec in specs {
            guard let entry = values[spec.key as String] as? [String: Any] else { continue }
            switch spec.style {
            case .distinguishedName:
                if let value = formatDistinguishedName(entry), !value.isEmpty {
                    fields.append(CertificateField(label: spec.label, value: value))
                }
            case .serialNumber:
                if serial.isEmpty, let value = plainEntryValue(entry), !value.isEmpty {
                    serial = value
                    fields.append(CertificateField(label: spec.label, value: value))
                }
            case .text:
                if let value = plainEntryValue(entry), !value.isEmpty {
                    fields.append(CertificateField(label: spec.label, value: value))
                }
            case .date:
                if let date = dateEntryValue(entry) {
                    fields.append(CertificateField(label: spec.label, value: iso8601String(date)))
                } else if let value = plainEntryValue(entry), !value.isEmpty {
                    fields.append(CertificateField(label: spec.label, value: value))
                }
            case .algorithm:
                if let value = formatAlgorithm(entry), !value.isEmpty {
                    fields.append(CertificateField(label: spec.label, value: value))
                }
            case .subjectAltName:
                if let value = formatSubjectAltName(entry), !value.isEmpty {
                    fields.append(CertificateField(label: spec.label, value: value))
                }
            }
        }

        // 若 CopySerialNumberData 取到了序列号，则把它放在 Subject/Issuer 之后（保持字段顺序稳定）。
        if !serial.isEmpty, !fields.contains(where: { $0.label == "Serial Number" }) {
            let insertIndex = min(3, fields.count)
            fields.insert(CertificateField(label: "Serial Number", value: serial), at: insertIndex)
        }

        let text = renderText(fields: fields)
        return DecodedCertificate(
            subjectSummary: summary,
            serialNumber: serial,
            fields: fields,
            text: text
        )
    }

    private static func copySerialNumber(_ certificate: SecCertificate) -> String? {
        var error: Unmanaged<CFError>?
        guard let data = SecCertificateCopySerialNumberData(certificate, &error) else { return nil }
        let bytes = data as Data
        guard !bytes.isEmpty else { return nil }
        // DER 用开头的 00 表示正数，不属于序列号本身；写法与 openssl 一致
        let significant = bytes.dropFirst(min(bytes.prefix { $0 == 0 }.count, bytes.count - 1))
        return significant.map { String(format: "%02X", UInt32($0)) }.joined()
    }

    // MARK: - 各字段格式化

    private static func keyValue(_ entry: [String: Any]) -> Any? {
        entry[kSecPropertyKeyValue as String]
    }

    private static func keyLabel(_ entry: [String: Any]) -> String {
        (entry[kSecPropertyKeyLabel as String] as? String) ?? ""
    }

    private static func childSections(_ entry: [String: Any]) -> [[String: Any]]? {
        guard let value = keyValue(entry) as? [Any] else { return nil }
        let children = value.compactMap { $0 as? [String: Any] }
        return children.isEmpty ? nil : children
    }

    private static func plainEntryValue(_ entry: [String: Any]) -> String? {
        guard let raw = keyValue(entry) else { return nil }
        return plainString(from: raw)
    }

    private static func plainString(from value: Any) -> String {
        if let string = value as? String { return string }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "Yes" : "No"
            }
            return number.stringValue
        }
        if let date = value as? Date {
            return iso8601String(date)
        }
        if let data = value as? Data {
            return data.map { String(format: "%02X", UInt32($0)) }.joined()
        }
        return String(describing: value)
    }

    private static func formatDistinguishedName(_ entry: [String: Any]) -> String? {
        guard let children = childSections(entry) else {
            return entry[kSecPropertyKeyValue as String] as? String
        }
        var parts: [String] = []
        for child in children {
            let label = keyLabel(child)
            guard let raw = keyValue(child) else { continue }
            let value = plainString(from: raw)
            guard !label.isEmpty else { continue }
            let short = dnShortLabels[label] ?? label
            parts.append("\(short)=\(value)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private static func formatSubjectAltName(_ entry: [String: Any]) -> String? {
        guard let children = childSections(entry) else {
            return plainEntryValue(entry)
        }
        var lines: [String] = []
        for child in children {
            let label = keyLabel(child)
            guard let raw = keyValue(child) else { continue }
            let value = plainString(from: raw)
            if label.lowercased() == "critical" && value.lowercased() == "no" {
                continue
            }
            lines.append("\(label): \(value)")
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func formatAlgorithm(_ entry: [String: Any]) -> String? {
        if let children = childSections(entry) {
            let algorithmChild = children.first {
                keyLabel($0).lowercased() == "algorithm"
            } ?? children.first
            if let child = algorithmChild, let raw = keyValue(child) {
                let oid = plainString(from: raw)
                if let name = algorithmNames[oid] {
                    return "\(name) (\(oid))"
                }
                return oid
            }
        }
        return plainEntryValue(entry)
    }

    private static func dateEntryValue(_ entry: [String: Any]) -> Date? {
        guard let raw = keyValue(entry) else { return nil }
        if let date = raw as? Date { return date }
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
            // SecCertificateCopyValues 的日期为 CFAbsoluteTime（2001-01-01 起的秒数）。
            return Date(timeIntervalSinceReferenceDate: number.doubleValue)
        }
        if let string = raw as? String {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: string)
        }
        return nil
    }

    private static func iso8601String(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func renderText(fields: [CertificateField]) -> String {
        var lines: [String] = ["Certificate:"]
        for field in fields {
            let valueLines = field.value
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init)
            if valueLines.count <= 1 {
                lines.append("  \(field.label): \(field.value)")
            } else {
                lines.append("  \(field.label):")
                for line in valueLines {
                    lines.append("    \(line)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}
