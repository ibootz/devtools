import Foundation

/// URL 编码模式。
enum URLEncodeMode: String, CaseIterable, Identifiable {
    /// RFC 3986 严格模式：只保留未保留字符 A-Z a-z 0-9 - . _ ~。
    case rfc3986
    /// HTML 表单模式（application/x-www-form-urlencoded）：空格编码为 +，额外保留 *。
    case form

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rfc3986: return "RFC 3986（严格）"
        case .form: return "表单（空格 → +）"
        }
    }
}

enum URLEncodeError: LocalizedError, Equatable {
    /// offset 为出错 "%" 在输入 UTF-8 字节序列中的 0 起偏移。
    case invalidPercentEncoding(offset: Int)
    case invalidUTF8

    var errorDescription: String? {
        switch self {
        case .invalidPercentEncoding(let offset):
            return "非法的百分号转义：偏移 \(offset) 处的 % 后必须跟两位十六进制数字"
        case .invalidUTF8:
            return "解码得到的字节不是合法的 UTF-8 文本"
        }
    }
}

/// 纯函数：URL 百分号编解码。
enum URLEncodeLogic {

    private static let uppercaseHex: [UInt8] = Array("0123456789ABCDEF".utf8)

    /// RFC 3986 unreserved：ALPHA / DIGIT / "-" / "." / "_" / "~"
    private static func isUnreserved(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) // A-Z
            || (byte >= 0x61 && byte <= 0x7A) // a-z
            || (byte >= 0x30 && byte <= 0x39) // 0-9
            || byte == 0x2D // -
            || byte == 0x2E // .
            || byte == 0x5F // _
            || byte == 0x7E // ~
    }

    /// 表单模式保留字符：字母数字 + "*" + "-" + "." + "_"；空格单独转成 "+"。
    private static func isFormUnreserved(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A)
            || (byte >= 0x61 && byte <= 0x7A)
            || (byte >= 0x30 && byte <= 0x39)
            || byte == 0x2A // *
            || byte == 0x2D // -
            || byte == 0x2E // .
            || byte == 0x5F // _
    }

    /// 编码。按 UTF-8 字节逐个处理，百分号后的十六进制大写。
    static func encode(_ text: String, mode: URLEncodeMode = .rfc3986) -> String {
        var output = ""
        output.reserveCapacity(text.utf8.count * 3)

        for byte in text.utf8 {
            let keep: Bool
            switch mode {
            case .rfc3986:
                keep = isUnreserved(byte)
            case .form:
                keep = isFormUnreserved(byte)
            }

            if keep {
                output.unicodeScalars.append(Unicode.Scalar(byte))
            } else if mode == .form && byte == 0x20 {
                output.append("+")
            } else {
                output.append("%")
                output.unicodeScalars.append(Unicode.Scalar(uppercaseHex[Int(byte >> 4)]))
                output.unicodeScalars.append(Unicode.Scalar(uppercaseHex[Int(byte & 0x0F)]))
            }
        }
        return output
    }

    /// 解码。百分号后不足两位或含非十六进制字符时抛错。
    /// 表单模式会把 "+" 还原为空格；RFC 3986 模式保留 "+" 原样。
    static func decode(_ text: String, mode: URLEncodeMode = .rfc3986) throws -> String {
        let bytes = Array(text.utf8)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)

        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x25 { // '%'
                guard index + 2 < bytes.count,
                      let high = hexValue(bytes[index + 1]),
                      let low = hexValue(bytes[index + 2]) else {
                    throw URLEncodeError.invalidPercentEncoding(offset: index)
                }
                output.append((high << 4) | low)
                index += 3
            } else if mode == .form && byte == 0x2B { // '+'
                output.append(0x20)
                index += 1
            } else {
                output.append(byte)
                index += 1
            }
        }

        guard let string = String(bytes: output, encoding: .utf8) else {
            throw URLEncodeError.invalidUTF8
        }
        return string
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30 // 0-9
        case 0x41...0x46: return byte - 0x41 + 10 // A-F
        case 0x61...0x66: return byte - 0x61 + 10 // a-f
        default: return nil
        }
    }
}
