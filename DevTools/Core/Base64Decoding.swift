import Foundation

/// Base64 解码失败的原因。各工具把它映射成自己的错误类型与文案。
enum Base64DecodingError: Error, Equatable {
    case invalidCharacter(Character)
    case invalidPadding
    case invalidLength
}

/// 全应用唯一的 Base64 解码入口。
enum Base64Decoding {

    private static let padding = UInt8(ascii: "=")
    private static let skipped: UInt8 = 0
    private static let rejected: UInt8 = 0xFF

    /// ASCII 字节 → 标准字母表字节；空白为 `skipped`，其余为 `rejected`。
    private static let asciiTable: [UInt8] = {
        var table = [UInt8](repeating: rejected, count: 256)
        for byte in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=".utf8 {
            table[Int(byte)] = byte
        }
        table[Int(UInt8(ascii: "-"))] = UInt8(ascii: "+")
        table[Int(UInt8(ascii: "_"))] = UInt8(ascii: "/")
        for byte in "\t\n\u{0B}\u{0C}\r ".utf8 {
            table[Int(byte)] = skipped
        }
        return table
    }()

    /// 解码标准或 URL-safe 字母表的 Base64；忽略空白，自动补齐缺失的填充。
    /// 空输入（含纯空白）返回空 Data，是否算错误由调用方决定；非空输入不会返回空 Data。
    /// - Parameter allowsExcessPadding: 为 true 时容忍末尾数量不对的 `=`，否则抛 `invalidPadding`。
    static func decode(
        _ text: String,
        allowsExcessPadding: Bool = false
    ) throws(Base64DecodingError) -> Data {
        var bytes = try normalizedBytes(text)
        guard !bytes.isEmpty else { return Data() }

        let digitCount = bytes.firstIndex(of: padding) ?? bytes.count
        let paddingCount = bytes.count - digitCount
        guard digitCount > 0, bytes[digitCount...].allSatisfy({ $0 == padding }) else {
            throw .invalidPadding
        }
        if !allowsExcessPadding && paddingCount > 2 {
            throw .invalidPadding
        }
        guard digitCount % 4 != 1 else {
            throw .invalidLength
        }
        let required = (4 - digitCount % 4) % 4
        guard allowsExcessPadding || paddingCount == 0 || paddingCount == required else {
            throw .invalidPadding
        }

        bytes.removeSubrange(digitCount...)
        bytes.append(contentsOf: repeatElement(padding, count: required))
        guard let data = Data(base64Encoded: Data(bytes)) else {
            throw .invalidPadding
        }
        return data
    }

    /// 去掉空白并统一成标准字母表。
    private static func normalizedBytes(_ text: String) throws(Base64DecodingError) -> [UInt8] {
        var result: [UInt8] = []
        result.reserveCapacity(text.utf8.count + 2)
        for byte in text.utf8 {
            let mapped = asciiTable[Int(byte)]
            if mapped == skipped { continue }
            if mapped == rejected { return try normalizedCharacters(text) }
            result.append(mapped)
        }
        return result
    }

    /// 逐字素簇检查：非 ASCII 空白照样忽略，非法字符以完整的字素簇报出。
    private static func normalizedCharacters(_ text: String) throws(Base64DecodingError) -> [UInt8] {
        var result: [UInt8] = []
        for character in text where !character.isWhitespace {
            guard let ascii = character.asciiValue, asciiTable[Int(ascii)] != rejected else {
                throw .invalidCharacter(character)
            }
            result.append(asciiTable[Int(ascii)])
        }
        return result
    }
}

extension String {
    /// 严格按 UTF-8 解码，非法字节返回 nil，不丢任何字节。
    /// `String(bytes:encoding:)` 会吞掉开头的 U+FEFF（BOM），这里按长度差补回。
    init?(strictUTF8 bytes: some Collection<UInt8>) {
        guard let text = String(bytes: bytes, encoding: .utf8) else { return nil }
        self = text.utf8.count == bytes.count ? text : "\u{FEFF}" + text
    }
}
