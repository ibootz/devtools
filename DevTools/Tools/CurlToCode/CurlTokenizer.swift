import Foundation

struct CurlTokenizer {
    private let bytes: [UInt8]
    private var index = 0
    private var current: [UInt8] = []

    private static let newline = UInt8(ascii: "\n")
    private static let backslash = UInt8(ascii: "\\")
    private static let singleQuote = UInt8(ascii: "'")
    private static let doubleQuote = UInt8(ascii: "\"")
    private static let dollar = UInt8(ascii: "$")

    /// CRLF 与 CR 统一成 LF，续行符才认得出 Windows 换行。
    init(_ input: String) {
        var normalized: [UInt8] = []
        normalized.reserveCapacity(input.utf8.count)
        var previous: UInt8 = 0
        for byte in input.utf8 {
            if byte == UInt8(ascii: "\r") {
                normalized.append(Self.newline)
            } else if byte != Self.newline || previous != UInt8(ascii: "\r") {
                normalized.append(byte)
            }
            previous = byte
        }
        bytes = normalized
    }

    mutating func tokens() throws -> [String] {
        var tokens: [String] = []
        while skipToNextToken() {
            tokens.append(try readToken())
        }
        return tokens
    }

    private func byte(at position: Int) -> UInt8? {
        position < bytes.count ? bytes[position] : nil
    }

    private static func isBlank(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") || byte == newline
    }

    /// 跳过空白与续行；到达输入末尾或命令分隔符时返回 false。
    private mutating func skipToNextToken() -> Bool {
        while let byte = byte(at: index) {
            if Self.isBlank(byte) {
                index += 1
            } else if byte == Self.backslash, index + 1 == bytes.count || bytes[index + 1] == Self.newline {
                index += 2
            } else {
                return byte != UInt8(ascii: "|") && byte != UInt8(ascii: ";") && byte != UInt8(ascii: "&")
            }
        }
        return false
    }

    private mutating func readToken() throws -> String {
        current = []
        while let byte = byte(at: index), !Self.isBlank(byte) {
            let next = self.byte(at: index + 1)
            switch byte {
            case Self.backslash:
                if let next, next != Self.newline { current.append(next) }
                index += 2
            case Self.singleQuote:
                index += 1
                try readSingleQuoted()
            case Self.doubleQuote:
                index += 1
                try readDoubleQuoted()
            case Self.dollar where next == Self.singleQuote:
                index += 2
                try readANSIQuoted()
            case Self.dollar where next == Self.doubleQuote:
                index += 2
                try readDoubleQuoted()
            default:
                current.append(byte)
                index += 1
            }
        }
        return String(decoding: current, as: UTF8.self)
    }

    private mutating func readSingleQuoted() throws {
        while let byte = byte(at: index) {
            index += 1
            if byte == Self.singleQuote { return }
            current.append(byte)
        }
        throw CurlParseError.unterminatedQuote
    }

    private mutating func readDoubleQuoted() throws {
        while let byte = byte(at: index) {
            index += 1
            if byte == Self.doubleQuote { return }
            guard byte == Self.backslash, let next = self.byte(at: index) else {
                current.append(byte)
                continue
            }
            index += 1
            switch next {
            case Self.newline:
                break
            case Self.doubleQuote, Self.backslash, Self.dollar, UInt8(ascii: "`"):
                current.append(next)
            default:
                current.append(byte)
                current.append(next)
            }
        }
        throw CurlParseError.unterminatedQuote
    }

    private mutating func readANSIQuoted() throws {
        while let byte = byte(at: index) {
            index += 1
            if byte == Self.singleQuote { return }
            if byte == Self.backslash, index < bytes.count {
                readANSIEscape()
            } else {
                current.append(byte)
            }
        }
        throw CurlParseError.unterminatedQuote
    }

    /// index 指向反斜杠的下一个字节。
    private mutating func readANSIEscape() {
        let escape = bytes[index]
        index += 1
        switch escape {
        case UInt8(ascii: "a"): current.append(0x07)
        case UInt8(ascii: "b"): current.append(0x08)
        case UInt8(ascii: "e"), UInt8(ascii: "E"): current.append(0x1B)
        case UInt8(ascii: "f"): current.append(0x0C)
        case UInt8(ascii: "n"): current.append(0x0A)
        case UInt8(ascii: "r"): current.append(0x0D)
        case UInt8(ascii: "t"): current.append(0x09)
        case UInt8(ascii: "v"): current.append(0x0B)
        case Self.backslash, Self.singleQuote, Self.doubleQuote, UInt8(ascii: "?"):
            current.append(escape)
        case UInt8(ascii: "0")...UInt8(ascii: "7"):
            index -= 1
            current.append(UInt8(truncatingIfNeeded: readDigits(radix: 8, limit: 3) ?? 0))
        case UInt8(ascii: "x"):
            if let value = readDigits(radix: 16, limit: 2) {
                current.append(UInt8(value))
            } else {
                current += [Self.backslash, escape]
            }
        case UInt8(ascii: "u"), UInt8(ascii: "U"):
            if let scalar = readUnicodeEscape(limit: escape == UInt8(ascii: "u") ? 4 : 8) {
                current.append(contentsOf: UTF8.encode(scalar)!)
            } else {
                current += [Self.backslash, escape]
            }
        default:
            current += [Self.backslash, escape]
        }
    }

    /// 浏览器「Copy as cURL」把 emoji 写成两个 `\u` 代理项，要合成一个字符。
    private mutating func readUnicodeEscape(limit: Int) -> Unicode.Scalar? {
        let start = index
        guard let first = readDigits(radix: 16, limit: limit) else { return nil }
        if let scalar = Unicode.Scalar(first) { return scalar }
        if (0xD800..<0xDC00).contains(first), byte(at: index) == Self.backslash, byte(at: index + 1) == UInt8(ascii: "u") {
            index += 2
            if let second = readDigits(radix: 16, limit: 4), (0xDC00..<0xE000).contains(second) {
                return Unicode.Scalar(0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00))
            }
        }
        index = start
        return nil
    }

    private mutating func readDigits(radix: Int, limit: Int) -> UInt32? {
        let start = index
        var value: UInt32 = 0
        while index - start < limit, let byte = byte(at: index),
              let digit = Character(Unicode.Scalar(byte)).hexDigitValue, digit < radix {
            value = value * UInt32(radix) + UInt32(digit)
            index += 1
        }
        return index > start ? value : nil
    }
}
