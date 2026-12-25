import Foundation

/// JSON → YAML 的纯逻辑层。
/// 发射器只输出合法 YAML：块风格、2 空格缩进；会按需给字符串加双引号，保证往返解析结果一致。
enum JSONToYAMLLogic {

    typealias JSONValue = JSONFormatterLogic.Value

    /// 解析 JSON 字符串并转换为 YAML 字符串。
    static func convert(_ json: String) throws -> String {
        let value = try JSONFormatterLogic.parse(json)
        return emit(value)
    }

    /// 把 JSON 值模型发射为 YAML 字符串（无尾随换行）。
    static func emit(_ value: JSONValue) -> String {
        renderLines(value, indent: 0).joined(separator: "\n")
    }

    // MARK: - 块渲染

    private static func renderLines(_ value: JSONValue, indent: Int) -> [String] {
        let pad = String(repeating: "  ", count: indent)
        switch value {
        case .null:
            return [pad + "null"]
        case .bool(let flag):
            return [pad + (flag ? "true" : "false")]
        case .number(let text):
            return [pad + text]
        case .string(let text):
            return [pad + yamlString(text)]
        case .array(let items):
            if items.isEmpty { return [pad + "[]"] }
            var lines: [String] = []
            for item in items {
                switch item {
                case .array(let nested) where !nested.isEmpty:
                    let child = renderLines(item, indent: indent + 1)
                    lines.append(pad + "- " + dropPrefix(child[0], count: (indent + 1) * 2))
                    lines.append(contentsOf: child.dropFirst())
                case .object(let entries) where !entries.isEmpty:
                    let child = renderLines(item, indent: indent + 1)
                    lines.append(pad + "- " + dropPrefix(child[0], count: (indent + 1) * 2))
                    lines.append(contentsOf: child.dropFirst())
                default:
                    lines.append(pad + "- " + renderInline(item))
                }
            }
            return lines
        case .object(let entries):
            if entries.isEmpty { return [pad + "{}"] }
            var lines: [String] = []
            for entry in entries {
                let key = yamlString(entry.key)
                switch entry.value {
                case .array(let items) where !items.isEmpty:
                    lines.append(pad + key + ":")
                    lines.append(contentsOf: renderLines(entry.value, indent: indent + 1))
                case .object(let nested) where !nested.isEmpty:
                    lines.append(pad + key + ":")
                    lines.append(contentsOf: renderLines(entry.value, indent: indent + 1))
                default:
                    lines.append(pad + key + ": " + renderInline(entry.value))
                }
            }
            return lines
        }
    }

    private static func dropPrefix(_ line: String, count: Int) -> String {
        guard line.count >= count else { return line }
        return String(line.dropFirst(count))
    }

    private static func renderInline(_ value: JSONValue) -> String {
        switch value {
        case .null: return "null"
        case .bool(let flag): return flag ? "true" : "false"
        case .number(let text): return text
        case .string(let text): return yamlString(text)
        case .array: return "[]"
        case .object: return "{}"
        }
    }

    // MARK: - 字符串引用规则

    private static let leadingIndicators: Set<Character> = [
        "-", "?", ":", ",", "[", "]", "{", "}", "#", "&", "*", "!", "|", ">",
        "'", "\"", "%", "@", "`"
    ]

    private static let forbiddenPlainCharacters: Set<Character> = [
        "[", "]", "{", "}", ",", "\"", "'", "\\"
    ]

    private static let reservedPlainWords: Set<String> = [
        "null", "~", "true", "false", "yes", "no", "on", "off", "y", "n",
        ".inf", "+.inf", "-.inf", ".nan", "+.nan", "-.nan"
    ]

    private static func yamlString(_ text: String) -> String {
        if canEmitPlain(text) {
            return text
        }
        return doubleQuoted(text)
    }

    private static func canEmitPlain(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        if text != text.trimmingCharacters(in: .whitespacesAndNewlines) { return false }
        if let first = text.first, leadingIndicators.contains(first) { return false }
        if text.contains(": ") || text.contains(":\t") || text.hasSuffix(":") { return false }
        if text.contains(" #") || text.contains("\t#") { return false }
        if text.hasPrefix("---") || text.hasPrefix("...") { return false }
        if text.contains(where: { forbiddenPlainCharacters.contains($0) }) { return false }
        let lower = text.lowercased()
        if reservedPlainWords.contains(lower) { return false }
        if YAMLJSONSupport.normalizeNumber(text) != nil { return false }
        if lower.hasPrefix("0b") || lower.hasPrefix("+0b") || lower.hasPrefix("-0b") { return false }
        if looksLikeTimestamp(text) { return false }
        for scalar in text.unicodeScalars {
            let value = scalar.value
            if value < 0x20 || value == 0x7F || value == 0x85 || value == 0x2028 || value == 0x2029 {
                return false
            }
        }
        return true
    }

    private static func looksLikeTimestamp(_ text: String) -> Bool {
        let chars = Array(text)
        guard chars.count >= 10 else { return false }
        for index in 0..<4 where !YAMLJSONSupport.isDigit(chars[index]) {
            return false
        }
        guard chars[4] == "-" else { return false }
        return YAMLJSONSupport.isDigit(chars[5])
            && YAMLJSONSupport.isDigit(chars[6])
            && chars[7] == "-"
            && YAMLJSONSupport.isDigit(chars[8])
            && YAMLJSONSupport.isDigit(chars[9])
    }

    private static func doubleQuoted(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x22:
                result += "\\\""
            case 0x5C:
                result += "\\\\"
            case 0x08:
                result += "\\b"
            case 0x0C:
                result += "\\f"
            case 0x0A:
                result += "\\n"
            case 0x0D:
                result += "\\r"
            case 0x09:
                result += "\\t"
            case 0x00...0x1F, 0x7F:
                result += String(format: "\\u%04x", scalar.value)
            case 0x85:
                result += "\\N"
            case 0x2028:
                result += "\\L"
            case 0x2029:
                result += "\\P"
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}
