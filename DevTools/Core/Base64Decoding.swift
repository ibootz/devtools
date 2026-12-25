import Foundation

/// Base64 解码失败的原因。各工具把它映射成自己的错误类型与文案。
enum Base64DecodingError: Error, Equatable {
    case invalidCharacter(Character)
    case invalidPadding
    case invalidLength
}

/// 全应用唯一的 Base64 解码入口。
enum Base64Decoding {

    private static let alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")

    /// 解码标准或 URL-safe 字母表的 Base64；忽略空白，自动补齐缺失的填充。
    /// 空输入（含纯空白）返回空 Data，是否算错误由调用方决定；非空输入不会返回空 Data。
    /// - Parameter allowsExcessPadding: 为 true 时容忍末尾数量不对的 `=`，否则抛 `invalidPadding`。
    static func decode(
        _ text: String,
        allowsExcessPadding: Bool = false
    ) throws(Base64DecodingError) -> Data {
        var normalized = ""
        normalized.reserveCapacity(text.utf8.count + 3)
        for character in text where !character.isWhitespace {
            let mapped: Character
            switch character {
            case "-": mapped = "+"
            case "_": mapped = "/"
            default: mapped = character
            }
            guard alphabet.contains(mapped) else {
                throw .invalidCharacter(character)
            }
            normalized.append(mapped)
        }
        guard !normalized.isEmpty else { return Data() }

        let digits = normalized.prefix { $0 != "=" }
        let padding = normalized[digits.endIndex...]
        guard !digits.isEmpty, padding.allSatisfy({ $0 == "=" }) else {
            throw .invalidPadding
        }
        if !allowsExcessPadding && padding.count > 2 {
            throw .invalidPadding
        }
        guard digits.count % 4 != 1 else {
            throw .invalidLength
        }
        let required = (4 - digits.count % 4) % 4
        guard allowsExcessPadding || padding.isEmpty || padding.count == required else {
            throw .invalidPadding
        }

        guard let data = Data(base64Encoded: digits + String(repeating: "=", count: required)) else {
            throw .invalidPadding
        }
        return data
    }
}
