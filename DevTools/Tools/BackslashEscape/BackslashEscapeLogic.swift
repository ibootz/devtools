import Foundation

/// 反斜杠转义选项（JSON 风格）。
struct BackslashEscapeOptions: Equatable {
    /// 是否把 "/" 转义为 "\/".
    var escapeSlash: Bool = false
    /// 是否把非 ASCII 字符转义为 \uXXXX（UTF-16 代码单元，BMP 之外用代理对）。
    var escapeUnicodeNonASCII: Bool = false

    static let `default` = BackslashEscapeOptions()
}

enum BackslashEscapeError: LocalizedError, Equatable {
    /// offset 按 Unicode 标量计（0 起）。
    case danglingBackslash(offset: Int)
    case invalidEscapeSequence(sequence: String, offset: Int)
    case invalidUnicodeEscape(sequence: String, offset: Int)

    var errorDescription: String? {
        switch self {
        case .danglingBackslash(let offset):
            return "偏移 \(offset) 处的反斜杠后没有可转义的字符"
        case .invalidEscapeSequence(let sequence, let offset):
            return "偏移 \(offset) 处存在不支持的转义序列：\\\(sequence)"
        case .invalidUnicodeEscape(let sequence, let offset):
            return "偏移 \(offset) 处的 Unicode 转义不合法：\\u\(sequence)"
        }
    }
}

/// 纯函数：JSON 风格的反斜杠转义与反转义。
///
/// 转义：`\` `"` `\n` `\t` `\r` `\b` `\f` 以及其他控制字符（`\u00XX`）；
/// 可选把 `/` 转义为 `\/`，可选把非 ASCII 字符转义为 `\uXXXX`（小写十六进制）。
/// 反转义：支持 `\" \\ \/ \b \f \n \r \t \uXXXX`（含 UTF-16 代理对）。
enum BackslashEscapeLogic {

    // MARK: - 转义

    static func escape(_ text: String, options: BackslashEscapeOptions = BackslashEscapeOptions()) -> String {
        var output = ""
        output.reserveCapacity(text.utf8.count)

        for scalar in text.unicodeScalars {
            let value = scalar.value
            switch scalar {
            case "\\":
                output += "\\\\"
            case "\"":
                output += "\\\""
            case "\n":
                output += "\\n"
            case "\t":
                output += "\\t"
            case "\r":
                output += "\\r"
            case "/" where options.escapeSlash:
                output += "\\/"
            case "\u{08}":
                output += "\\b"
            case "\u{0C}":
                output += "\\f"
            default:
                if value < 0x20 {
                    appendUnicodeEscape(value, to: &output)
                } else if options.escapeUnicodeNonASCII && value > 0x7F {
                    if value <= 0xFFFF {
                        appendUnicodeEscape(value, to: &output)
                    } else {
                        let adjusted = value - 0x10000
                        appendUnicodeEscape(0xD800 + (adjusted >> 10), to: &output)
                        appendUnicodeEscape(0xDC00 + (adjusted & 0x3FF), to: &output)
                    }
                } else {
                    output.unicodeScalars.append(scalar)
                }
            }
        }
        return output
    }

    private static let hexDigits = Array("0123456789abcdef".unicodeScalars)

    /// 追加 `\uXXXX`（小写十六进制）。`value` 不超过 0xFFFF。
    private static func appendUnicodeEscape(_ value: UInt32, to output: inout String) {
        output += "\\u"
        for shift in [12, 8, 4, 0] as [UInt32] {
            output.unicodeScalars.append(hexDigits[Int((value >> shift) & 0xF)])
        }
    }

    // MARK: - 反转义

    static func unescape(_ text: String) throws -> String {
        let scalars = Array(text.unicodeScalars)
        var output = ""
        output.reserveCapacity(text.utf8.count)
        var index = 0

        while index < scalars.count {
            let scalar = scalars[index]
            guard scalar == "\\" else {
                output.unicodeScalars.append(scalar)
                index += 1
                continue
            }

            guard index + 1 < scalars.count else {
                throw BackslashEscapeError.danglingBackslash(offset: index)
            }

            let next = scalars[index + 1]
            switch next {
            case "n":
                output.append("\n")
                index += 2
            case "t":
                output.append("\t")
                index += 2
            case "r":
                output.append("\r")
                index += 2
            case "\\":
                output.append("\\")
                index += 2
            case "\"":
                output.append("\"")
                index += 2
            case "/":
                output.append("/")
                index += 2
            case "b":
                output.append("\u{08}")
                index += 2
            case "f":
                output.append("\u{0C}")
                index += 2
            case "u":
                let first = try parseHex4(scalars, at: index)
                if first.value >= 0xD800 && first.value <= 0xDBFF {
                    // 高代理：必须紧跟 \uXXXX 低代理
                    guard first.next + 1 < scalars.count,
                          scalars[first.next] == "\\",
                          scalars[first.next + 1] == "u" else {
                        throw BackslashEscapeError.invalidUnicodeEscape(
                            sequence: sequenceString(scalars, from: index + 2, count: 4),
                            offset: index
                        )
                    }
                    let second = try parseHex4(scalars, at: first.next)
                    guard second.value >= 0xDC00 && second.value <= 0xDFFF else {
                        throw BackslashEscapeError.invalidUnicodeEscape(
                            sequence: sequenceString(scalars, from: index + 2, count: 10),
                            offset: index
                        )
                    }
                    let combined = 0x10000 + ((first.value - 0xD800) << 10) + (second.value - 0xDC00)
                    guard let decoded = Unicode.Scalar(combined) else {
                        throw BackslashEscapeError.invalidUnicodeEscape(
                            sequence: sequenceString(scalars, from: index + 2, count: 10),
                            offset: index
                        )
                    }
                    output.unicodeScalars.append(decoded)
                    index = second.next
                } else if first.value >= 0xDC00 && first.value <= 0xDFFF {
                    // 孤立低代理不合法
                    throw BackslashEscapeError.invalidUnicodeEscape(
                        sequence: sequenceString(scalars, from: index + 2, count: 4),
                        offset: index
                    )
                } else {
                    guard let decoded = Unicode.Scalar(first.value) else {
                        throw BackslashEscapeError.invalidUnicodeEscape(
                            sequence: sequenceString(scalars, from: index + 2, count: 4),
                            offset: index
                        )
                    }
                    output.unicodeScalars.append(decoded)
                    index = first.next
                }
            default:
                throw BackslashEscapeError.invalidEscapeSequence(
                    sequence: String(next),
                    offset: index
                )
            }
        }
        return output
    }

    // MARK: - 私有辅助

    /// 解析 `\uXXXX`（start 指向反斜杠，要求 scalars[start + 1] == "u"），返回原始 16 位值与下一个位置。
    private static func parseHex4(_ scalars: [Unicode.Scalar], at start: Int) throws -> (value: UInt32, next: Int) {
        guard start + 5 < scalars.count else {
            throw BackslashEscapeError.invalidUnicodeEscape(
                sequence: sequenceString(scalars, from: start + 2, count: 4),
                offset: start
            )
        }
        var value: UInt32 = 0
        for offset in 2...5 {
            guard let digit = hexDigit(scalars[start + offset]) else {
                throw BackslashEscapeError.invalidUnicodeEscape(
                    sequence: sequenceString(scalars, from: start + 2, count: 4),
                    offset: start
                )
            }
            value = (value << 4) | digit
        }
        return (value, start + 6)
    }

    private static func hexDigit(_ scalar: Unicode.Scalar) -> UInt32? {
        switch scalar.value {
        case 0x30...0x39: return scalar.value - 0x30
        case 0x41...0x46: return scalar.value - 0x41 + 10
        case 0x61...0x66: return scalar.value - 0x61 + 10
        default: return nil
        }
    }

    private static func sequenceString(_ scalars: [Unicode.Scalar], from start: Int, count: Int) -> String {
        guard start < scalars.count else { return "" }
        let end = min(scalars.count, start + count)
        var result = ""
        for scalar in scalars[start..<end] {
            result.unicodeScalars.append(scalar)
        }
        return result
    }
}
