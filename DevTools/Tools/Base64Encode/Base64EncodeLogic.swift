import Foundation

/// Base64 字母表变体。
enum Base64EncodeVariant: String, CaseIterable, Identifiable {
    case standard
    case urlSafe

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Standard (+/)"
        case .urlSafe: return "URL safe (-_)"
        }
    }
}

/// Base64 字符串编码选项。
struct Base64EncodeOptions: Equatable {
    /// 字母表：标准（+/）或 URL-safe（-_）。
    var variant: Base64EncodeVariant = .standard
    /// 是否输出末尾的 "=" 填充。
    var includePadding: Bool = true
    /// 是否每 76 个字符插入一个换行符（MIME 风格）。
    var wrapAt76: Bool = false
}

enum Base64EncodeError: LocalizedError, Equatable {
    case invalidCharacter(Character)
    case invalidPadding
    case invalidLength
    case invalidUTF8

    var errorDescription: String? {
        switch self {
        case .invalidCharacter(let character):
            return "输入包含非 Base64 字符：\(character)"
        case .invalidPadding:
            return "Base64 填充（=）的位置或数量不正确"
        case .invalidLength:
            return "Base64 字符串长度不合法（无法通过补全 = 对齐到 4 的倍数）"
        case .invalidUTF8:
            return "解码得到的字节不是合法的 UTF-8 文本"
        }
    }
}

/// 纯函数：Base64 字符串编解码。
enum Base64EncodeLogic {

    /// MIME 规定的换行宽度。
    static let lineLength = 76

    // MARK: - 编码

    static func encode(_ text: String, options: Base64EncodeOptions = Base64EncodeOptions()) -> String {
        let data = Data(text.utf8)
        var result = data.base64EncodedString()

        if options.variant == .urlSafe {
            result = result
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
        }
        if !options.includePadding {
            result = result.replacingOccurrences(of: "=", with: "")
        }
        if options.wrapAt76 && !result.isEmpty {
            result = wrapLines(result, width: lineLength)
        }
        return result
    }

    /// 按固定宽度插入换行符，末尾不追加换行。
    static func wrapLines(_ text: String, width: Int = lineLength) -> String {
        guard width > 0, text.count > width else { return text }
        var lines: [String] = []
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: width, limitedBy: text.endIndex) ?? text.endIndex
            lines.append(String(text[start..<end]))
            start = end
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - 解码

    /// 解码为 UTF-8 文本。容错空白、缺失的填充与 URL-safe 字母表；非法字符或非法填充抛错。
    static func decode(_ text: String) throws -> String {
        let data = try decodeToData(text)
        guard let string = String(data: data, encoding: .utf8) else {
            throw Base64EncodeError.invalidUTF8
        }
        return string
    }

    /// 解码为原始字节。容错空白、缺失的填充与 URL-safe 字母表；非法字符或非法填充抛错。
    static func decodeToData(_ text: String) throws -> Data {
        do {
            return try Base64Decoding.decode(text)
        } catch {
            switch error {
            case .invalidCharacter(let character): throw Base64EncodeError.invalidCharacter(character)
            case .invalidPadding: throw Base64EncodeError.invalidPadding
            case .invalidLength: throw Base64EncodeError.invalidLength
            }
        }
    }
}
