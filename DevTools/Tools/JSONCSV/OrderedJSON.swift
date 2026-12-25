import Foundation

/// 有序 JSON 成员：保留 JSON 源码中的键出现顺序。
struct OrderedJSONMember: Equatable {
    let key: String
    var value: OrderedJSONValue
}

/// 保留对象键顺序与数字原始文本的 JSON 值模型。
/// 供本组工具（json2csv、csv2json、php2json、json2php、phpserializer、phpunserializer、querystringparser）共用。
indirect enum OrderedJSONValue: Equatable {
    case null
    case bool(Bool)
    /// 数字保留 JSON 源码中的原始文本（例如 "42"、"3.14"、"1e5"），保证输出稳定。
    case number(String)
    case string(String)
    case array([OrderedJSONValue])
    case object([OrderedJSONMember])

    var typeName: String {
        switch self {
        case .null: return "null"
        case .bool: return "boolean"
        case .number: return "number"
        case .string: return "string"
        case .array: return "array"
        case .object: return "object"
        }
    }
}

enum OrderedJSONError: LocalizedError, Equatable {
    case emptyInput
    /// 语法错误；offset 为按 Unicode 标量计数的偏移（从 0 起）。
    case invalidSyntax(String, offset: Int)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "JSON 输入为空"
        case .invalidSyntax(let message, let offset):
            return "JSON 语法错误：\(message)（偏移 \(offset)）"
        }
    }
}

/// 手写的有序 JSON 解析器：保留对象键顺序、数字原始文本，并给出带偏移的错误信息。
/// 内部按 Unicode 标量（而非 Character）遍历，避免 Swift 把 CRLF 合并成单个 Character。
struct OrderedJSONParser {
    private let scalars: [Unicode.Scalar]
    private var index = 0

    private init(text: String) {
        scalars = Array(text.unicodeScalars)
    }

    static func parse(_ text: String) throws -> OrderedJSONValue {
        var parser = OrderedJSONParser(text: text)
        parser.skipWhitespace()
        guard !parser.isAtEnd else { throw OrderedJSONError.emptyInput }
        let value = try parser.parseValue()
        parser.skipWhitespace()
        guard parser.isAtEnd else {
            throw OrderedJSONError.invalidSyntax("JSON 值之后存在多余内容", offset: parser.index)
        }
        return value
    }

    // MARK: - 基础读取

    private var isAtEnd: Bool { index >= scalars.count }

    private func current() -> Unicode.Scalar? {
        index < scalars.count ? scalars[index] : nil
    }

    private mutating func skipWhitespace() {
        while index < scalars.count {
            switch scalars[index] {
            case " ", "\t", "\n", "\r":
                index += 1
            default:
                return
            }
        }
    }

    // MARK: - 值

    private mutating func parseValue() throws -> OrderedJSONValue {
        skipWhitespace()
        guard let c = current() else {
            throw OrderedJSONError.invalidSyntax("意外的输入结束", offset: index)
        }
        switch c {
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
        case "-", "0"..."9":
            return try parseNumber()
        default:
            throw OrderedJSONError.invalidSyntax("意外的字符 '\(c)'", offset: index)
        }
    }

    private mutating func expectLiteral(_ literal: String) throws {
        let start = index
        let literalScalars = Array(literal.unicodeScalars)
        guard index + literalScalars.count <= scalars.count else {
            throw OrderedJSONError.invalidSyntax("意外的输入结束", offset: start)
        }
        for (offset, expected) in literalScalars.enumerated() {
            guard scalars[index + offset] == expected else {
                throw OrderedJSONError.invalidSyntax("无效的字面量", offset: start)
            }
        }
        index += literalScalars.count
    }

    private mutating func parseString() throws -> String {
        let start = index
        index += 1 // 跳过起始引号
        var result = ""
        while index < scalars.count {
            let c = scalars[index]
            if c == "\"" {
                index += 1
                return result
            }
            if c == "\\" {
                let escapeStart = index
                index += 1
                guard index < scalars.count else {
                    throw OrderedJSONError.invalidSyntax("字符串中的转义序列不完整", offset: escapeStart)
                }
                let escape = scalars[index]
                index += 1
                switch escape {
                case "\"": result.unicodeScalars.append("\"")
                case "\\": result.unicodeScalars.append("\\")
                case "/": result.unicodeScalars.append("/")
                case "b": result.unicodeScalars.append("\u{08}")
                case "f": result.unicodeScalars.append("\u{0C}")
                case "n": result.unicodeScalars.append("\n")
                case "r": result.unicodeScalars.append("\r")
                case "t": result.unicodeScalars.append("\t")
                case "u":
                    let codeUnit = try parseHex4(offset: escapeStart)
                    if (0xD800...0xDBFF).contains(codeUnit) {
                        guard index + 1 < scalars.count, scalars[index] == "\\", scalars[index + 1] == "u" else {
                            throw OrderedJSONError.invalidSyntax("无效的 Unicode 代理对", offset: escapeStart)
                        }
                        index += 2
                        let low = try parseHex4(offset: escapeStart)
                        guard (0xDC00...0xDFFF).contains(low) else {
                            throw OrderedJSONError.invalidSyntax("无效的 Unicode 代理对", offset: escapeStart)
                        }
                        let scalarValue = 0x10000 + ((codeUnit - 0xD800) << 10) + (low - 0xDC00)
                        guard let scalar = Unicode.Scalar(scalarValue) else {
                            throw OrderedJSONError.invalidSyntax("无效的 Unicode 码点", offset: escapeStart)
                        }
                        result.unicodeScalars.append(scalar)
                    } else if (0xDC00...0xDFFF).contains(codeUnit) {
                        throw OrderedJSONError.invalidSyntax("无效的 Unicode 代理对", offset: escapeStart)
                    } else {
                        guard let scalar = Unicode.Scalar(codeUnit) else {
                            throw OrderedJSONError.invalidSyntax("无效的 Unicode 码点", offset: escapeStart)
                        }
                        result.unicodeScalars.append(scalar)
                    }
                default:
                    throw OrderedJSONError.invalidSyntax("无效的转义字符 '\\\(escape)'", offset: escapeStart)
                }
                continue
            }
            if c.value < 0x20 {
                throw OrderedJSONError.invalidSyntax("字符串中包含未转义的控制字符", offset: index)
            }
            result.unicodeScalars.append(c)
            index += 1
        }
        throw OrderedJSONError.invalidSyntax("字符串未终止", offset: start)
    }

    private mutating func parseHex4(offset: Int) throws -> UInt32 {
        guard index + 4 <= scalars.count else {
            throw OrderedJSONError.invalidSyntax("不完整的 \\u 转义", offset: offset)
        }
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard let digit = hexDigitValue(scalars[index]) else {
                throw OrderedJSONError.invalidSyntax("无效的 \\u 转义", offset: offset)
            }
            value = value * 16 + digit
            index += 1
        }
        return value
    }

    private func hexDigitValue(_ scalar: Unicode.Scalar) -> UInt32? {
        switch scalar.value {
        case 0x30...0x39: return scalar.value - 0x30
        case 0x41...0x46: return scalar.value - 0x41 + 10
        case 0x61...0x66: return scalar.value - 0x61 + 10
        default: return nil
        }
    }

    private mutating func parseNumber() throws -> OrderedJSONValue {
        let start = index
        if current() == "-" { index += 1 }
        guard let first = current() else {
            throw OrderedJSONError.invalidSyntax("无效的数字", offset: start)
        }
        if first == "0" {
            index += 1
        } else if first >= "1" && first <= "9" {
            index += 1
            while let c = current(), c >= "0" && c <= "9" { index += 1 }
        } else {
            throw OrderedJSONError.invalidSyntax("无效的数字", offset: start)
        }
        if current() == "." {
            index += 1
            let digitStart = index
            while let c = current(), c >= "0" && c <= "9" { index += 1 }
            guard index > digitStart else {
                throw OrderedJSONError.invalidSyntax("小数点后缺少数字", offset: start)
            }
        }
        if let c = current(), c == "e" || c == "E" {
            index += 1
            if let sign = current(), sign == "+" || sign == "-" { index += 1 }
            let digitStart = index
            while let c = current(), c >= "0" && c <= "9" { index += 1 }
            guard index > digitStart else {
                throw OrderedJSONError.invalidSyntax("指数部分缺少数字", offset: start)
            }
        }
        var raw = ""
        raw.unicodeScalars.append(contentsOf: scalars[start..<index])
        return .number(raw)
    }

    private mutating func parseObject() throws -> OrderedJSONValue {
        index += 1 // '{'
        var members: [OrderedJSONMember] = []
        skipWhitespace()
        if current() == "}" {
            index += 1
            return .object([])
        }
        while true {
            skipWhitespace()
            guard let c = current(), c == "\"" else {
                throw OrderedJSONError.invalidSyntax("对象的键必须是字符串", offset: index)
            }
            let key = try parseString()
            skipWhitespace()
            guard current() == ":" else {
                throw OrderedJSONError.invalidSyntax("对象的键之后缺少 ':'", offset: index)
            }
            index += 1
            let value = try parseValue()
            if let existing = members.firstIndex(where: { $0.key == key }) {
                members[existing].value = value
            } else {
                members.append(OrderedJSONMember(key: key, value: value))
            }
            skipWhitespace()
            guard let separator = current() else {
                throw OrderedJSONError.invalidSyntax("对象缺少右花括号 '}'", offset: index)
            }
            if separator == "," {
                index += 1
                continue
            }
            if separator == "}" {
                index += 1
                return .object(members)
            }
            throw OrderedJSONError.invalidSyntax("对象中缺少 ',' 或 '}'", offset: index)
        }
    }

    private mutating func parseArray() throws -> OrderedJSONValue {
        index += 1 // '['
        var items: [OrderedJSONValue] = []
        skipWhitespace()
        if current() == "]" {
            index += 1
            return .array([])
        }
        while true {
            items.append(try parseValue())
            skipWhitespace()
            guard let separator = current() else {
                throw OrderedJSONError.invalidSyntax("数组缺少右方括号 ']'", offset: index)
            }
            if separator == "," {
                index += 1
                continue
            }
            if separator == "]" {
                index += 1
                return .array(items)
            }
            throw OrderedJSONError.invalidSyntax("数组中缺少 ',' 或 ']'", offset: index)
        }
    }
}

/// 把 OrderedJSONValue 序列化为 JSON 文本（紧凑或 2 空格缩进美化）。
struct OrderedJSONWriter {
    static func serialize(_ value: OrderedJSONValue, pretty: Bool = true, indentUnit: String = "  ") -> String {
        var output = ""
        append(value, to: &output, pretty: pretty, indentUnit: indentUnit, level: 0)
        return output
    }

    static func escapeString(_ text: String) -> String {
        var output = "\""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x22: output += "\\\""
            case 0x5C: output += "\\\\"
            case 0x0A: output += "\\n"
            case 0x0D: output += "\\r"
            case 0x09: output += "\\t"
            case 0x08: output += "\\b"
            case 0x0C: output += "\\f"
            case 0x00...0x1F:
                output += String(format: "\\u%04x", scalar.value)
            default:
                output.unicodeScalars.append(scalar)
            }
        }
        output += "\""
        return output
    }

    private static func append(
        _ value: OrderedJSONValue,
        to output: inout String,
        pretty: Bool,
        indentUnit: String,
        level: Int
    ) {
        switch value {
        case .null:
            output += "null"
        case .bool(let flag):
            output += flag ? "true" : "false"
        case .number(let raw):
            output += raw
        case .string(let text):
            output += escapeString(text)
        case .array(let items):
            guard !items.isEmpty else {
                output += "[]"
                return
            }
            if !pretty {
                output += "["
                for (offset, item) in items.enumerated() {
                    if offset > 0 { output += "," }
                    append(item, to: &output, pretty: false, indentUnit: indentUnit, level: level + 1)
                }
                output += "]"
                return
            }
            output += "[\n"
            let innerIndent = String(repeating: indentUnit, count: level + 1)
            for (offset, item) in items.enumerated() {
                output += innerIndent
                append(item, to: &output, pretty: true, indentUnit: indentUnit, level: level + 1)
                output += offset < items.count - 1 ? ",\n" : "\n"
            }
            output += String(repeating: indentUnit, count: level) + "]"
        case .object(let members):
            guard !members.isEmpty else {
                output += "{}"
                return
            }
            if !pretty {
                output += "{"
                for (offset, member) in members.enumerated() {
                    if offset > 0 { output += "," }
                    output += escapeString(member.key) + ":"
                    append(member.value, to: &output, pretty: false, indentUnit: indentUnit, level: level + 1)
                }
                output += "}"
                return
            }
            output += "{\n"
            let innerIndent = String(repeating: indentUnit, count: level + 1)
            for (offset, member) in members.enumerated() {
                output += innerIndent
                output += escapeString(member.key) + ": "
                append(member.value, to: &output, pretty: true, indentUnit: indentUnit, level: level + 1)
                output += offset < members.count - 1 ? ",\n" : "\n"
            }
            output += String(repeating: indentUnit, count: level) + "}"
        }
    }
}
