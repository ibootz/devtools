import Foundation

/// JSON → YAML 的纯逻辑层。
/// 发射器只输出合法 YAML：块风格、2 空格缩进；会按需给字符串加双引号，保证往返解析结果一致。
enum JSONToYAMLLogic {

    /// 解析 JSON 字符串并转换为 YAML 字符串；YAML 不允许重复的键，与 `JSON.parse` 一样保留最后一个。
    static func convert(_ json: String) throws -> String {
        try DeepStack.run { emit(try JSONDocument.parse(json, duplicateKeys: .lastWins)) }
    }

    /// 把 JSON 值模型发射为 YAML 字符串（无尾随换行）。
    static func emit(_ value: JSONValue) -> String {
        DeepStack.run {
            var output = ""
            append(value, indent: 0, to: &output)
            return output
        }
    }

    // MARK: - 块渲染

    /// 首行接在 `output` 当前行之后，其余各行自行缩进。
    private static func append(_ value: JSONValue, indent: Int, to output: inout String) {
        switch value {
        case .null:
            output += "null"
        case .bool(let flag):
            output += flag ? "true" : "false"
        case .number(let text):
            output += text
        case .string(let text):
            appendString(text, to: &output)
        case .array(let items):
            if items.isEmpty { output += "[]" }
            for (offset, item) in items.enumerated() {
                if offset > 0 { appendLineBreak(indent: indent, to: &output) }
                output += "- "
                append(item, indent: indent + 1, to: &output)
            }
        case .object(let members):
            if members.isEmpty { output += "{}" }
            for (offset, member) in members.enumerated() {
                if offset > 0 { appendLineBreak(indent: indent, to: &output) }
                appendString(member.key, to: &output)
                output += ":"
                if isFilledContainer(member.value) {
                    appendLineBreak(indent: indent + 1, to: &output)
                } else {
                    output += " "
                }
                append(member.value, indent: indent + 1, to: &output)
            }
        }
    }

    private static func isFilledContainer(_ value: JSONValue) -> Bool {
        switch value {
        case .array(let items): return !items.isEmpty
        case .object(let members): return !members.isEmpty
        default: return false
        }
    }

    private static func appendLineBreak(indent: Int, to output: inout String) {
        output += "\n"
        for _ in 0..<indent { output += "  " }
    }

    // MARK: - 字符串引用规则

    private static let leadingIndicators = Set("-?:,[]{}#&*!|>'\"%@`".unicodeScalars)

    private static let forbiddenPlainScalars = Set("[]{},\"'\\".unicodeScalars)

    /// 含 YAML 1.1 的布尔值、合并键 `<<` 与默认值 `=`：许多解析器仍按 1.1 解释它们。
    private static let reservedPlainWords: Set<String> = [
        "null", "~", "true", "false", "yes", "no", "on", "off", "y", "n", "<<", "=",
        ".inf", "+.inf", "-.inf", ".nan", "+.nan", "-.nan"
    ]

    private static func appendString(_ text: String, to output: inout String) {
        if canEmitPlain(text) {
            output += text
        } else {
            appendDoubleQuoted(text, to: &output)
        }
    }

    /// 按标量判断：按 Character 判断时，与组合字符相连的引号、空格会漏判。
    private static func canEmitPlain(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        guard let first = scalars.first, let last = scalars.last,
              !leadingIndicators.contains(first), last != ":",
              !CharacterSet.whitespacesAndNewlines.contains(first),
              !CharacterSet.whitespacesAndNewlines.contains(last) else { return false }
        var previous: Unicode.Scalar = "a"
        for scalar in scalars {
            if forbiddenPlainScalars.contains(scalar) || needsEscape(scalar) { return false }
            if previous == ":", YAMLJSONSupport.isBlank(scalar) { return false }
            if scalar == "#", YAMLJSONSupport.isBlank(previous) { return false }
            previous = scalar
        }
        return !text.hasPrefix("...")
            && !reservedPlainWords.contains(text.lowercased())
            && !looksLikeNumber(text)
            && !looksLikeTimestamp(text)
    }

    /// 除本工具的数字外，还包括 YAML 1.1 的二进制与六十进制写法（`12:30` 会被读成 750）。
    private static func looksLikeNumber(_ text: String) -> Bool {
        let lower = text.lowercased().replacingOccurrences(of: "_", with: "")
        let body = lower.hasPrefix("+") ? lower.dropFirst() : lower[...]
        if body.hasPrefix("0b") || YAMLJSONSupport.normalizeNumber(lower) != nil { return true }
        if body.hasPrefix("0x") {
            return body.unicodeScalars.dropFirst(2).allSatisfy { YAMLJSONSupport.hexValue($0) != nil }
        }
        return body.contains(":")
            && body.unicodeScalars.allSatisfy { YAMLJSONSupport.isDigit($0) || $0 == ":" || $0 == "." }
    }

    /// 以 `年-月-日` 开头，月、日可以是一位数。
    private static func looksLikeTimestamp(_ text: String) -> Bool {
        var rest = text.unicodeScalars[...]
        func takeDigits(_ allowed: ClosedRange<Int>) -> Bool {
            let digits = rest.prefix(allowed.upperBound).prefix(while: YAMLJSONSupport.isDigit)
            rest = rest.dropFirst(digits.count)
            return allowed.contains(digits.count)
        }
        func takeDash() -> Bool {
            guard rest.first == "-" else { return false }
            rest.removeFirst()
            return true
        }
        return takeDigits(4...4) && takeDash() && takeDigits(1...2) && takeDash() && takeDigits(1...2)
    }

    /// YAML 的可打印字符集不含 C0、C1 控制字符与 BOM。
    private static func needsEscape(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00...0x1F, 0x7F...0x9F, 0x2028, 0x2029, 0xFEFF, 0xFFFE, 0xFFFF: return true
        default: return false
        }
    }

    private static func appendDoubleQuoted(_ text: String, to output: inout String) {
        output += "\""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x22: output += "\\\""
            case 0x5C: output += "\\\\"
            case 0x08: output += "\\b"
            case 0x0C: output += "\\f"
            case 0x0A: output += "\\n"
            case 0x0D: output += "\\r"
            case 0x09: output += "\\t"
            case 0x85: output += "\\N"
            case 0x2028: output += "\\L"
            case 0x2029: output += "\\P"
            default:
                if needsEscape(scalar) {
                    output += String(format: "\\u%04x", scalar.value)
                } else {
                    output.unicodeScalars.append(scalar)
                }
            }
        }
        output += "\""
    }
}
