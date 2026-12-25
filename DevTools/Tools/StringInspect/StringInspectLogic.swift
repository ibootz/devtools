import Foundation

/// 字符串检查器中编码/解码相关的错误类型。
enum StringInspectError: Error, LocalizedError, Equatable {
    case encodingFailed
    case invalidBase64
    case invalidUTF8

    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "编码或解码失败。"
        case .invalidBase64:
            return "无效的 Base64 字符串。"
        case .invalidUTF8:
            return "解码结果不是有效的 UTF-8 文本。"
        }
    }
}

/// 字符串统计结果。
struct StringInspectStats: Equatable {
    /// 扩展字素簇数量（Swift `String.count`）。
    let characterCount: Int
    let utf8ByteCount: Int
    let utf16CodeUnitCount: Int
    /// Unicode 标量（码点）数量。
    let unicodeScalarCount: Int
    /// 连续字母/数字序列的数量。
    let wordCount: Int
    let lineCount: Int
    let sentenceCount: Int
}

/// 单个码点的信息。
struct CodePointInfo: Equatable, Identifiable {
    let index: Int
    let scalarValue: UInt32
    /// 形如 `U+0041`，至少 4 位十六进制大写。
    let unicode: String
    let character: String
    /// 该标量的 UTF-8 字节（大写十六进制，空格分隔）。
    let utf8Hex: String

    var id: Int { index }
}

/// 常用文本变换结果。
struct StringTransformations: Equatable {
    let reversed: String
    let uppercased: String
    let lowercased: String
    let urlEncoded: String
    let base64: String
}

/// 字符串检查器的纯逻辑实现。
enum StringInspectLogic {

    private static let sentenceTerminators: Set<Character> = [".", "!", "?", "。", "！", "？"]
    private static let lineBreaks: Set<Character> = ["\n", "\r", "\r\n", "\u{2028}", "\u{2029}"]
    private static let urlUnreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    // MARK: - 统计

    static func stats(of text: String) -> StringInspectStats {
        StringInspectStats(
            characterCount: text.count,
            utf8ByteCount: text.utf8.count,
            utf16CodeUnitCount: text.utf16.count,
            unicodeScalarCount: text.unicodeScalars.count,
            wordCount: wordCount(of: text),
            lineCount: lineCount(of: text),
            sentenceCount: sentenceCount(of: text)
        )
    }

    static func wordCount(of text: String) -> Int {
        var count = 0
        var inWord = false
        for character in text {
            let isWordCharacter = character.isLetter || character.isNumber
            if isWordCharacter {
                if !inWord {
                    count += 1
                    inWord = true
                }
            } else {
                inWord = false
            }
        }
        return count
    }

    /// 空串返回 0；否则为换行符数量 + 1（`\r\n` 视为一次换行）。
    static func lineCount(of text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        var count = 1
        for character in text where lineBreaks.contains(character) {
            count += 1
        }
        return count
    }

    /// 以 `.` `!` `?` `。` `！` `？` 为句末标点，统计包含非空白内容的片段数。
    static func sentenceCount(of text: String) -> Int {
        var count = 0
        var hasContent = false
        for character in text {
            if sentenceTerminators.contains(character) {
                if hasContent {
                    count += 1
                    hasContent = false
                }
            } else if !character.isWhitespace && !character.isNewline {
                hasContent = true
            }
        }
        if hasContent {
            count += 1
        }
        return count
    }

    // MARK: - 码点

    static func codePoints(of text: String) -> [CodePointInfo] {
        var result: [CodePointInfo] = []
        result.reserveCapacity(text.unicodeScalars.count)
        for (index, scalar) in text.unicodeScalars.enumerated() {
            let hex = String(scalar.value, radix: 16, uppercase: true)
            let padded = String(repeating: "0", count: max(0, 4 - hex.count)) + hex
            let bytes = Array(String(scalar).utf8).map { byte -> String in
                let text = String(byte, radix: 16, uppercase: true)
                return text.count == 1 ? "0" + text : text
            }.joined(separator: " ")
            result.append(
                CodePointInfo(
                    index: index,
                    scalarValue: scalar.value,
                    unicode: "U+" + padded,
                    character: String(scalar),
                    utf8Hex: bytes
                )
            )
        }
        return result
    }

    // MARK: - 变换

    /// 按扩展字素簇反转，组合字符不会被拆散。
    static func reverse(_ text: String) -> String {
        String(text.reversed())
    }

    static func toUpperCase(_ text: String) -> String {
        text.uppercased()
    }

    static func toLowerCase(_ text: String) -> String {
        text.lowercased()
    }

    /// RFC 3986 百分号编码：仅保留 `A-Z a-z 0-9 - . _ ~`，空格编码为 `%20`。
    static func urlEncode(_ text: String) throws -> String {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: urlUnreserved) else {
            throw StringInspectError.encodingFailed
        }
        return encoded
    }

    /// 百分号解码；非法转义序列抛 `encodingFailed`。
    static func urlDecode(_ text: String) throws -> String {
        guard let decoded = text.removingPercentEncoding else {
            throw StringInspectError.encodingFailed
        }
        return decoded
    }

    /// 标准 Base64 编码（无换行）。
    static func base64Encode(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
    }

    /// Base64 解码为 UTF-8 文本（解码前忽略空白字符）。
    static func base64Decode(_ text: String) throws -> String {
        let compact = text.filter { !$0.isWhitespace }
        guard !compact.isEmpty else { return "" }
        guard let data = Data(base64Encoded: compact) else {
            throw StringInspectError.invalidBase64
        }
        guard let decoded = String(data: data, encoding: .utf8) else {
            throw StringInspectError.invalidUTF8
        }
        return decoded
    }

    /// 一次计算全部常用文本变换；URL 编码失败时抛出错误。
    static func transformations(of text: String) throws -> StringTransformations {
        StringTransformations(
            reversed: reverse(text),
            uppercased: toUpperCase(text),
            lowercased: toLowerCase(text),
            urlEncoded: try urlEncode(text),
            base64: base64Encode(text)
        )
    }
}
