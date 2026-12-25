import Foundation

/// JSON 格式化、校验与压缩的纯逻辑层。
/// 自带递归下降解析器，便于在报错中给出精确的行号/列号，并保留数字字面量与键的原始顺序。
enum JSONFormatterLogic {

    // MARK: - 选项与结果类型

    enum IndentStyle: String, CaseIterable, Identifiable {
        case twoSpaces
        case fourSpaces
        case tab

        var id: String { rawValue }

        var title: String {
            switch self {
            case .twoSpaces: return "2 空格"
            case .fourSpaces: return "4 空格"
            case .tab: return "Tab"
            }
        }

        var unit: String {
            switch self {
            case .twoSpaces: return "  "
            case .fourSpaces: return "    "
            case .tab: return "\t"
            }
        }
    }

    struct Options: Equatable {
        var indentStyle: IndentStyle
        var sortKeys: Bool
        var escapeNonASCII: Bool

        init(indentStyle: IndentStyle = .twoSpaces, sortKeys: Bool = false, escapeNonASCII: Bool = false) {
            self.indentStyle = indentStyle
            self.sortKeys = sortKeys
            self.escapeNonASCII = escapeNonASCII
        }
    }

    struct ValidationInfo: Equatable {
        let valueType: String
        let summary: String
    }

    struct ParseError: LocalizedError, Equatable {
        let message: String
        let line: Int
        let column: Int

        var errorDescription: String? {
            "第 \(line) 行第 \(column) 列：\(message)"
        }
    }

    // MARK: - JSON 值模型

    struct Entry: Equatable {
        let key: String
        var value: Value
    }

    indirect enum Value: Equatable {
        case null
        case bool(Bool)
        case number(String)
        case string(String)
        case array([Value])
        case object([Entry])

        var typeName: String {
            switch self {
            case .null: return "Null"
            case .bool: return "Boolean"
            case .number: return "Number"
            case .string: return "String"
            case .array: return "Array"
            case .object: return "Object"
            }
        }
    }

    // MARK: - 公开逻辑 API

    /// 严格解析 JSON；失败时抛出带行号/列号的 `ParseError`。
    static func parse(_ input: String) throws -> Value {
        var parser = Parser(input)
        return try parser.parseTopLevel()
    }

    /// 美化输出 JSON。
    static func format(_ input: String, options: Options = Options()) throws -> String {
        let value = try parse(input)
        return serialize(value, options: options)
    }

    /// 压缩输出 JSON（无多余空白）。
    static func minify(_ input: String, options: Options = Options()) throws -> String {
        let value = try parse(input)
        return serializeMinified(value, sortKeys: options.sortKeys, escapeNonASCII: options.escapeNonASCII)
    }

    /// 校验 JSON 是否合法；合法时返回类型与摘要，非法时抛出 `ParseError`。
    static func validate(_ input: String) throws -> ValidationInfo {
        let value = try parse(input)
        let summary: String
        switch value {
        case .object(let entries):
            summary = "有效的 JSON：对象（\(entries.count) 个键）"
        case .array(let items):
            summary = "有效的 JSON：数组（\(items.count) 个元素）"
        case .string:
            summary = "有效的 JSON：字符串"
        case .number:
            summary = "有效的 JSON：数字"
        case .bool:
            summary = "有效的 JSON：布尔值"
        case .null:
            summary = "有效的 JSON：null"
        }
        return ValidationInfo(valueType: value.typeName, summary: summary)
    }

    /// 按选项把 JSON 值序列化为带缩进的字符串。
    static func serialize(_ value: Value, options: Options = Options()) -> String {
        var output = ""
        appendPretty(value, indentLevel: 0, options: options, to: &output)
        return output
    }

    /// 把 JSON 值序列化为压缩字符串。
    static func serializeMinified(_ value: Value, sortKeys: Bool = false, escapeNonASCII: Bool = false) -> String {
        var output = ""
        appendMinified(value, sortKeys: sortKeys, escapeNonASCII: escapeNonASCII, to: &output)
        return output
    }

    // MARK: - 序列化

    private static func orderedEntries(_ entries: [Entry], sortKeys: Bool) -> [Entry] {
        guard sortKeys else { return entries }
        return entries
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.key == rhs.element.key {
                    return lhs.offset < rhs.offset
                }
                return lhs.element.key < rhs.element.key
            }
            .map(\.element)
    }

    private static func appendPretty(_ value: Value, indentLevel: Int, options: Options, to output: inout String) {
        switch value {
        case .null:
            output += "null"
        case .bool(let flag):
            output += flag ? "true" : "false"
        case .number(let text):
            output += text
        case .string(let text):
            output += escapeString(text, escapeNonASCII: options.escapeNonASCII)
        case .array(let items):
            if items.isEmpty {
                output += "[]"
                return
            }
            let unit = options.indentStyle.unit
            output += "[\n"
            for (index, item) in items.enumerated() {
                output += String(repeating: unit, count: indentLevel + 1)
                appendPretty(item, indentLevel: indentLevel + 1, options: options, to: &output)
                if index < items.count - 1 {
                    output += ","
                }
                output += "\n"
            }
            output += String(repeating: unit, count: indentLevel)
            output += "]"
        case .object(let entries):
            if entries.isEmpty {
                output += "{}"
                return
            }
            let ordered = orderedEntries(entries, sortKeys: options.sortKeys)
            let unit = options.indentStyle.unit
            output += "{\n"
            for (index, entry) in ordered.enumerated() {
                output += String(repeating: unit, count: indentLevel + 1)
                output += escapeString(entry.key, escapeNonASCII: options.escapeNonASCII)
                output += ": "
                appendPretty(entry.value, indentLevel: indentLevel + 1, options: options, to: &output)
                if index < ordered.count - 1 {
                    output += ","
                }
                output += "\n"
            }
            output += String(repeating: unit, count: indentLevel)
            output += "}"
        }
    }

    private static func appendMinified(_ value: Value, sortKeys: Bool, escapeNonASCII: Bool, to output: inout String) {
        switch value {
        case .null:
            output += "null"
        case .bool(let flag):
            output += flag ? "true" : "false"
        case .number(let text):
            output += text
        case .string(let text):
            output += escapeString(text, escapeNonASCII: escapeNonASCII)
        case .array(let items):
            output += "["
            for (index, item) in items.enumerated() {
                if index > 0 { output += "," }
                appendMinified(item, sortKeys: sortKeys, escapeNonASCII: escapeNonASCII, to: &output)
            }
            output += "]"
        case .object(let entries):
            let ordered = orderedEntries(entries, sortKeys: sortKeys)
            output += "{"
            for (index, entry) in ordered.enumerated() {
                if index > 0 { output += "," }
                output += escapeString(entry.key, escapeNonASCII: escapeNonASCII)
                output += ":"
                appendMinified(entry.value, sortKeys: sortKeys, escapeNonASCII: escapeNonASCII, to: &output)
            }
            output += "}"
        }
    }

    private static func escapeString(_ string: String, escapeNonASCII: Bool) -> String {
        var result = "\""
        for scalar in string.unicodeScalars {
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
            case 0x00...0x1F:
                result += String(format: "\\u%04x", scalar.value)
            default:
                if escapeNonASCII && scalar.value > 0x7E {
                    if scalar.value <= 0xFFFF {
                        result += String(format: "\\u%04x", scalar.value)
                    } else {
                        let adjusted = scalar.value - 0x10000
                        let high = 0xD800 + (adjusted >> 10)
                        let low = 0xDC00 + (adjusted & 0x3FF)
                        result += String(format: "\\u%04x\\u%04x", high, low)
                    }
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        result += "\""
        return result
    }

    // MARK: - 解析器

    private struct Parser {
        let chars: [Character]
        var index: Int = 0
        var line: Int = 1
        var column: Int = 1

        init(_ input: String) {
            let normalized = input
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            self.chars = Array(normalized)
        }

        var isAtEnd: Bool { index >= chars.count }
        var current: Character? { isAtEnd ? nil : chars[index] }

        func error(_ message: String) -> ParseError {
            ParseError(message: message, line: line, column: column)
        }

        mutating func advance() -> Character {
            let ch = chars[index]
            index += 1
            if ch == "\n" {
                line += 1
                column = 1
            } else {
                column += 1
            }
            return ch
        }

        mutating func skipWhitespace() {
            while let ch = current, ch == " " || ch == "\t" || ch == "\n" {
                _ = advance()
            }
        }

        mutating func parseTopLevel() throws -> Value {
            let value = try parseValue()
            skipWhitespace()
            if current != nil {
                throw error("JSON 值之后存在多余内容")
            }
            return value
        }

        mutating func parseValue() throws -> Value {
            skipWhitespace()
            guard let ch = current else {
                throw error("意外的输入结束：期望一个 JSON 值")
            }
            switch ch {
            case "{":
                return try parseObject()
            case "[":
                return try parseArray()
            case "\"":
                return .string(try parseString())
            case "t":
                try expectLiteral("true")
                return .bool(true)
            case "f":
                try expectLiteral("false")
                return .bool(false)
            case "n":
                try expectLiteral("null")
                return .null
            default:
                if ch == "-" || isDigit(ch) {
                    return .number(try parseNumber())
                }
                throw error("意外的字符 '\(ch)'")
            }
        }

        mutating func expectLiteral(_ literal: String) throws {
            for expected in literal {
                guard let ch = current else {
                    throw error("无效的字面量（期望 true/false/null）")
                }
                if ch != expected {
                    throw error("无效的字面量（期望 true/false/null）")
                }
                _ = advance()
            }
        }

        mutating func parseObject() throws -> Value {
            _ = advance() // {
            skipWhitespace()
            if current == "}" {
                _ = advance()
                return .object([])
            }
            var entries: [Entry] = []
            while true {
                skipWhitespace()
                guard let ch = current else {
                    throw error("意外的输入结束：对象未闭合")
                }
                guard ch == "\"" else {
                    throw error("对象的键必须使用双引号字符串")
                }
                let key = try parseString()
                skipWhitespace()
                guard current == ":" else {
                    throw error("期望 ':'")
                }
                _ = advance()
                let value = try parseValue()
                entries.append(Entry(key: key, value: value))
                skipWhitespace()
                guard let separator = current else {
                    throw error("意外的输入结束：对象未闭合")
                }
                if separator == "," {
                    _ = advance()
                    continue
                }
                if separator == "}" {
                    _ = advance()
                    break
                }
                throw error("期望 ',' 或 '}'")
            }
            return .object(entries)
        }

        mutating func parseArray() throws -> Value {
            _ = advance() // [
            skipWhitespace()
            if current == "]" {
                _ = advance()
                return .array([])
            }
            var items: [Value] = []
            while true {
                let value = try parseValue()
                items.append(value)
                skipWhitespace()
                guard let separator = current else {
                    throw error("意外的输入结束：数组未闭合")
                }
                if separator == "," {
                    _ = advance()
                    continue
                }
                if separator == "]" {
                    _ = advance()
                    break
                }
                throw error("期望 ',' 或 ']'")
            }
            return .array(items)
        }

        mutating func parseString() throws -> String {
            _ = advance() // opening quote
            var result = ""
            while true {
                guard let ch = current else {
                    throw error("字符串未闭合")
                }
                if ch == "\"" {
                    _ = advance()
                    return result
                }
                if ch == "\\" {
                    _ = advance()
                    guard let escape = current else {
                        throw error("字符串未闭合")
                    }
                    switch escape {
                    case "\"":
                        result.append("\"")
                        _ = advance()
                    case "\\":
                        result.append("\\")
                        _ = advance()
                    case "/":
                        result.append("/")
                        _ = advance()
                    case "b":
                        result.append("\u{08}")
                        _ = advance()
                    case "f":
                        result.append("\u{0C}")
                        _ = advance()
                    case "n":
                        result.append("\n")
                        _ = advance()
                    case "r":
                        result.append("\r")
                        _ = advance()
                    case "t":
                        result.append("\t")
                        _ = advance()
                    case "u":
                        _ = advance()
                        let scalar = try parseUnicodeEscape()
                        result.unicodeScalars.append(scalar)
                    default:
                        throw error("无效的转义序列")
                    }
                    continue
                }
                if let scalar = singleScalar(of: ch), scalar.value < 0x20 {
                    throw error("字符串中包含未转义的控制字符")
                }
                result.append(ch)
                _ = advance()
            }
        }

        mutating func parseUnicodeEscape() throws -> Unicode.Scalar {
            let first = try parseHex4()
            if first >= 0xD800 && first <= 0xDBFF {
                guard current == "\\" else {
                    throw error("无效的代理项转义")
                }
                _ = advance()
                guard current == "u" else {
                    throw error("无效的代理项转义")
                }
                _ = advance()
                let second = try parseHex4()
                guard second >= 0xDC00 && second <= 0xDFFF else {
                    throw error("无效的代理项转义")
                }
                let combined = 0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00)
                guard let scalar = Unicode.Scalar(combined) else {
                    throw error("无效的 Unicode 转义")
                }
                return scalar
            }
            if first >= 0xDC00 && first <= 0xDFFF {
                throw error("无效的代理项转义")
            }
            guard let scalar = Unicode.Scalar(first) else {
                throw error("无效的 Unicode 转义")
            }
            return scalar
        }

        mutating func parseHex4() throws -> UInt32 {
            var value: UInt32 = 0
            for _ in 0..<4 {
                guard let ch = current, let digit = hexValue(ch) else {
                    throw error("无效的 Unicode 转义")
                }
                value = value * 16 + digit
                _ = advance()
            }
            return value
        }

        mutating func parseNumber() throws -> String {
            var text = ""
            if current == "-" {
                text.append("-")
                _ = advance()
            }
            guard let first = current else {
                throw error("无效的数字")
            }
            if first == "0" {
                text.append("0")
                _ = advance()
                if let next = current, isDigit(next) {
                    throw error("无效的数字：不允许前导零")
                }
            } else if isDigit(first) {
                text.append(first)
                _ = advance()
                while let next = current, isDigit(next) {
                    text.append(next)
                    _ = advance()
                }
            } else {
                throw error("无效的数字")
            }
            if current == "." {
                text.append(".")
                _ = advance()
                guard let digit = current, isDigit(digit) else {
                    throw error("无效的数字：小数点后缺少数字")
                }
                while let next = current, isDigit(next) {
                    text.append(next)
                    _ = advance()
                }
            }
            if let exponentMark = current, exponentMark == "e" || exponentMark == "E" {
                text.append(exponentMark)
                _ = advance()
                if let sign = current, sign == "+" || sign == "-" {
                    text.append(sign)
                    _ = advance()
                }
                guard let digit = current, isDigit(digit) else {
                    throw error("无效的数字：指数部分缺少数字")
                }
                while let next = current, isDigit(next) {
                    text.append(next)
                    _ = advance()
                }
            }
            return text
        }

        func isDigit(_ ch: Character) -> Bool {
            ch >= "0" && ch <= "9"
        }

        func hexValue(_ ch: Character) -> UInt32? {
            guard let scalar = singleScalar(of: ch) else { return nil }
            switch scalar.value {
            case 0x30...0x39: return scalar.value - 0x30
            case 0x41...0x46: return scalar.value - 0x41 + 10
            case 0x61...0x66: return scalar.value - 0x61 + 10
            default: return nil
            }
        }

        func singleScalar(of ch: Character) -> Unicode.Scalar? {
            guard ch.unicodeScalars.count == 1 else { return nil }
            return ch.unicodeScalars.first
        }
    }
}
