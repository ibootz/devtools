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

    private static let uppercaseDigits = Array("0123456789ABCDEF".utf8)
    private static let lowercaseDigits = Array("0123456789abcdef".utf8)

    static func encode(_ text: String, options: ASCII2HexOptions = ASCII2HexOptions()) -> String {
        let digits = options.letterCase == .uppercase ? uppercaseDigits : lowercaseDigits
        let separator = Array(options.separator.value.utf8)

        var output: [UInt8] = []
        output.reserveCapacity(text.utf8.count * (2 + separator.count))
        for byte in text.utf8 {
            if !output.isEmpty { output.append(contentsOf: separator) }
            output.append(digits[Int(byte >> 4)])
            output.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: output, as: UTF8.self)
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
}
