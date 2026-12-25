import Foundation
import CryptoKit

/// 支持的哈希算法。
enum HashAlgorithm: String, CaseIterable, Identifiable {
    case md5 = "MD5"
    case sha1 = "SHA-1"
    case sha256 = "SHA-256"
    case sha384 = "SHA-384"
    case sha512 = "SHA-512"

    var id: String { rawValue }

    /// 界面显示名。
    var title: String { rawValue }
}

/// 单个算法的哈希结果。
struct HashResult: Equatable, Identifiable {
    let algorithm: HashAlgorithm
    let value: String

    var id: String { algorithm.rawValue }
}

/// MD5 / SHA-1 / SHA-2 系列哈希的纯逻辑实现（CryptoKit + Insecure）。
enum HashingLogic {

    /// 计算 UTF-8 字符串的哈希，输出小写或大写十六进制。
    static func hash(_ string: String, algorithm: HashAlgorithm, uppercase: Bool = false) -> String {
        hash(data: Data(string.utf8), algorithm: algorithm, uppercase: uppercase)
    }

    /// 计算原始字节的哈希，输出小写或大写十六进制。
    static func hash(data: Data, algorithm: HashAlgorithm, uppercase: Bool = false) -> String {
        let digest: [UInt8]
        switch algorithm {
        case .md5:
            digest = Array(Insecure.MD5.hash(data: data))
        case .sha1:
            digest = Array(Insecure.SHA1.hash(data: data))
        case .sha256:
            digest = Array(SHA256.hash(data: data))
        case .sha384:
            digest = Array(SHA384.hash(data: data))
        case .sha512:
            digest = Array(SHA512.hash(data: data))
        }
        let hex = digest.map { byte -> String in
            let text = String(byte, radix: 16, uppercase: uppercase)
            return text.count == 1 ? "0" + text : text
        }.joined()
        return hex
    }

    /// 一次计算全部 5 种算法的哈希。
    static func allHashes(of string: String, uppercase: Bool = false) -> [HashResult] {
        HashAlgorithm.allCases.map { algorithm in
            HashResult(
                algorithm: algorithm,
                value: hash(string, algorithm: algorithm, uppercase: uppercase)
            )
        }
    }
}
