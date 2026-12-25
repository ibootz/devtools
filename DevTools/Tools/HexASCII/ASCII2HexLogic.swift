import Foundation

/// 十六进制字节之间的分隔符。
enum ASCII2HexSeparator: String, CaseIterable, Identifiable {
    case none
    case space
    case comma
    case dash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "无分隔"
        case .space: return "空格"
        case .comma: return "逗号"
        case .dash: return "短横线 (-)"
        }
    }

    var value: String {
        switch self {
        case .none: return ""
        case .space: return " "
        case .comma: return ","
        case .dash: return "-"
        }
    }
}

/// 十六进制字母大小写。
enum ASCII2HexCase: String, CaseIterable, Identifiable {
    case uppercase
    case lowercase

    var id: String { rawValue }
    var title: String { self == .uppercase ? "大写 (AB)" : "小写 (ab)" }
}

/// ASCII 转 Hex 选项。
struct ASCII2HexOptions: Equatable {
    var separator: ASCII2HexSeparator = .space
    var letterCase: ASCII2HexCase = .uppercase

    static let `default` = ASCII2HexOptions()
}

/// 纯函数：文本 → 十六进制字符串（按 UTF-8 字节转换）。
enum ASCII2HexLogic {

    static func encode(_ text: String, options: ASCII2HexOptions = ASCII2HexOptions()) -> String {
        let bytes = Array(text.utf8)
        guard !bytes.isEmpty else { return "" }
        let isUppercase = options.letterCase == .uppercase
        let separator = options.separator.value

        var parts: [String] = []
        parts.reserveCapacity(bytes.count)
        for byte in bytes {
            parts.append(hexByte(byte, uppercase: isUppercase))
        }
        return parts.joined(separator: separator)
    }

    static func encode(
        _ text: String,
        separator: ASCII2HexSeparator,
        uppercase: Bool = true
    ) -> String {
        encode(
            text,
            options: ASCII2HexOptions(
                separator: separator,
                letterCase: uppercase ? .uppercase : .lowercase
            )
        )
    }

    private static func hexByte(_ byte: UInt8, uppercase: Bool) -> String {
        let digits: [Character] = uppercase
            ? Array("0123456789ABCDEF")
            : Array("0123456789abcdef")
        var result = ""
        result.append(digits[Int(byte >> 4)])
        result.append(digits[Int(byte & 0x0F)])
        return result
    }
}
