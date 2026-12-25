import Foundation

/// JSON 值：数字保留源码原文，对象保留键序。
indirect enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([JSONValue])
    case object([JSONMember])
}

struct JSONMember: Equatable {
    let key: String
    var value: JSONValue
}

struct JSONParseError: LocalizedError, Equatable {
    let message: String
    /// 行列均从 1 起；列按 Unicode 标量计数，CRLF、LF、CR 各算一次换行。
    let line: Int
    let column: Int

    var errorDescription: String? {
        "第 \(line) 行第 \(column) 列：\(message)"
    }
}

/// 按 Unicode 标量逐个比较的键：String 的 == 按规范等价比较，会把两种写法的 é 当成同一个键。
struct ExactKey: Hashable {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    static func == (lhs: ExactKey, rhs: ExactKey) -> Bool {
        lhs.text.utf8.elementsEqual(rhs.text.utf8)
    }

    func hash(into hasher: inout Hasher) {
        var text = text
        text.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
    }
}

/// 全部工具共用的 JSON 解析与序列化入口。
enum JSONDocument {

    /// 允许的最大嵌套层数。值的释放会逐层递归，调用方持有深层值时须处在 `DeepStack` 内。
    static let maxDepth = 2000

    enum DuplicateKeyPolicy {
        /// 按出现顺序保留全部成员。
        case keepAll
        /// 后出现的值覆盖先出现的值，位置仍为首次出现处。
        case lastWins
    }

    /// 严格按 RFC 8259 解析。
    static func parse(_ text: String, duplicateKeys: DuplicateKeyPolicy) throws -> JSONValue {
        try DeepStack.run {
            var parser = JSONDocumentParser(text, duplicateKeys: duplicateKeys)
            return try parser.parseDocument()
        }
    }

    /// `indent` 为每级缩进文本，传 nil 输出无空白的紧凑格式。
    static func serialize(
        _ value: JSONValue,
        indent: String? = "  ",
        sortKeys: Bool = false,
        escapeNonASCII: Bool = false
    ) -> String {
        DeepStack.run {
            var writer = JSONDocumentWriter(indent: indent, sortKeys: sortKeys, escapeNonASCII: escapeNonASCII)
            writer.append(value, level: 0)
            return writer.output
        }
    }
}

// MARK: - 解析

/// 按 Unicode 标量遍历：按 Character 遍历时，引号会与其后的组合字符并成一个字符而认不出来。
private struct JSONDocumentParser {
    private let scalars: [Unicode.Scalar]
    private let duplicateKeys: JSONDocument.DuplicateKeyPolicy
    private var index = 0
    private var depth = 0

    init(_ text: String, duplicateKeys: JSONDocument.DuplicateKeyPolicy) {
        scalars = Array(text.unicodeScalars)
        self.duplicateKeys = duplicateKeys
    }

    mutating func parseDocument() throws -> JSONValue {
        let value = try parseValue()
        skipWhitespace()
        guard current == nil else { throw error("JSON 值之后存在多余内容") }
        return value
    }

    private var current: Unicode.Scalar? {
        index < scalars.count ? scalars[index] : nil
    }

    /// 以当前位置构造错误；行列只在出错时才计算。
    private func error(_ message: String) -> JSONParseError {
        var line = 1
        var column = 1
        for position in 0..<index {
            switch scalars[position] {
            case "\r" where position + 1 < scalars.count && scalars[position + 1] == "\n":
                continue
            case "\n", "\r":
                line += 1
                column = 1
            default:
                column += 1
            }
        }
        return JSONParseError(message: message, line: line, column: column)
    }

    private mutating func skipWhitespace() {
        while let scalar = current, scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" {
            index += 1
        }
    }

    private mutating func parseValue() throws -> JSONValue {
        skipWhitespace()
        guard let scalar = current else { throw error("意外的输入结束：期望一个 JSON 值") }
        switch scalar {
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
            return .number(try parseNumber())
        default:
            throw error("意外的字符 '\(scalar)'")
        }
    }

    private mutating func expectLiteral(_ literal: String) throws {
        for expected in literal.unicodeScalars {
            guard current == expected else { throw error("无效的字面量（期望 true/false/null）") }
            index += 1
        }
    }

    private mutating func enterContainer() throws {
        depth += 1
        guard depth <= JSONDocument.maxDepth else { throw error("嵌套超过 \(JSONDocument.maxDepth) 层") }
        index += 1
    }

    private mutating func parseObject() throws -> JSONValue {
        try enterContainer()
        defer { depth -= 1 }
        if skipEmptyBody(closing: "}") { return .object([]) }
        var members = MemberList()
        repeat {
            let key = try parseKey()
            members.append(JSONMember(key: key, value: try parseValue()), duplicateKeys: duplicateKeys)
        } while try consumeSeparator(closing: "}", unclosed: "意外的输入结束：对象未闭合")
        return .object(members.items)
    }

    private mutating func parseArray() throws -> JSONValue {
        try enterContainer()
        defer { depth -= 1 }
        if skipEmptyBody(closing: "]") { return .array([]) }
        var items: [JSONValue] = []
        repeat {
            items.append(try parseValue())
        } while try consumeSeparator(closing: "]", unclosed: "意外的输入结束：数组未闭合")
        return .array(items)
    }

    private mutating func skipEmptyBody(closing: Unicode.Scalar) -> Bool {
        skipWhitespace()
        guard current == closing else { return false }
        index += 1
        return true
    }

    /// 消费元素之后的 ',' 或右括号；返回是否还有下一个元素。
    private mutating func consumeSeparator(closing: Unicode.Scalar, unclosed: String) throws -> Bool {
        skipWhitespace()
        guard let scalar = current else { throw error(unclosed) }
        guard scalar == "," || scalar == closing else { throw error("期望 ',' 或 '\(closing)'") }
        index += 1
        return scalar == ","
    }

    /// 解析对象的键并消费其后的冒号。
    private mutating func parseKey() throws -> String {
        skipWhitespace()
        guard let quote = current else { throw error("意外的输入结束：对象未闭合") }
        guard quote == "\"" else { throw error("对象的键必须使用双引号字符串") }
        let key = try parseString()
        skipWhitespace()
        guard current == ":" else { throw error("期望 ':'") }
        index += 1
        return key
    }

    private struct MemberList {
        private(set) var items: [JSONMember] = []
        private var positions: [ExactKey: Int] = [:]

        mutating func append(_ member: JSONMember, duplicateKeys: JSONDocument.DuplicateKeyPolicy) {
            if duplicateKeys == .lastWins {
                let key = ExactKey(member.key)
                if let position = positions[key] {
                    items[position].value = member.value
                    return
                }
                positions[key] = items.count
            }
            items.append(member)
        }
    }

    private mutating func parseString() throws -> String {
        index += 1
        var result = String.UnicodeScalarView()
        while let scalar = current {
            switch scalar {
            case "\"":
                index += 1
                return String(result)
            case "\\":
                index += 1
                result.append(try parseEscape())
            case "\u{00}"..."\u{1F}":
                throw error("字符串中包含未转义的控制字符")
            default:
                result.append(scalar)
                index += 1
            }
        }
        throw error("字符串未闭合")
    }

    /// 解析反斜杠之后的部分。
    private mutating func parseEscape() throws -> Unicode.Scalar {
        guard let escape = current else { throw error("字符串未闭合") }
        let decoded: Unicode.Scalar
        switch escape {
        case "\"", "\\", "/": decoded = escape
        case "b": decoded = "\u{08}"
        case "f": decoded = "\u{0C}"
        case "n": decoded = "\n"
        case "r": decoded = "\r"
        case "t": decoded = "\t"
        case "u":
            index += 1
            return try parseUnicodeEscape()
        default:
            throw error("无效的转义序列")
        }
        index += 1
        return decoded
    }

    private mutating func parseUnicodeEscape() throws -> Unicode.Scalar {
        let first = try parseHex4()
        if let scalar = Unicode.Scalar(first) { return scalar }
        // 到这里 first 必为代理项：只接受「高代理 + 低代理」。
        guard first < 0xDC00, current == "\\" else { throw error("无效的代理项转义") }
        index += 1
        guard current == "u" else { throw error("无效的代理项转义") }
        index += 1
        let second = try parseHex4()
        guard (0xDC00...0xDFFF).contains(second),
              let scalar = Unicode.Scalar(0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00)) else {
            throw error("无效的代理项转义")
        }
        return scalar
    }

    private mutating func parseHex4() throws -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard let scalar = current, scalar.isASCII, let digit = Character(scalar).hexDigitValue else {
                throw error("无效的 Unicode 转义")
            }
            value = value * 16 + UInt32(digit)
            index += 1
        }
        return value
    }

    private mutating func parseNumber() throws -> String {
        let start = index
        if current == "-" { index += 1 }
        if current == "0" {
            index += 1
            if isAtDigit { throw error("无效的数字：不允许前导零") }
        } else {
            try skipDigits(orThrow: "无效的数字")
        }
        if current == "." {
            index += 1
            try skipDigits(orThrow: "无效的数字：小数点后缺少数字")
        }
        if current == "e" || current == "E" {
            index += 1
            if current == "+" || current == "-" { index += 1 }
            try skipDigits(orThrow: "无效的数字：指数部分缺少数字")
        }
        return String(String.UnicodeScalarView(scalars[start..<index]))
    }

    private var isAtDigit: Bool {
        guard let scalar = current else { return false }
        return scalar >= "0" && scalar <= "9"
    }

    private mutating func skipDigits(orThrow message: String) throws {
        guard isAtDigit else { throw error(message) }
        while isAtDigit { index += 1 }
    }
}

// MARK: - 序列化

private struct JSONDocumentWriter {
    let indent: String?
    let sortKeys: Bool
    let escapeNonASCII: Bool
    private(set) var output = ""

    init(indent: String?, sortKeys: Bool, escapeNonASCII: Bool) {
        self.indent = indent
        self.sortKeys = sortKeys
        self.escapeNonASCII = escapeNonASCII
    }

    mutating func append(_ value: JSONValue, level: Int) {
        switch value {
        case .null:
            output += "null"
        case .bool(let flag):
            output += flag ? "true" : "false"
        case .number(let text):
            output += text
        case .string(let text):
            appendString(text)
        case .array(let items):
            output += "["
            for (offset, item) in items.enumerated() {
                if offset > 0 { output += "," }
                appendLineBreak(level: level + 1)
                append(item, level: level + 1)
            }
            if !items.isEmpty { appendLineBreak(level: level) }
            output += "]"
        case .object(let members):
            output += "{"
            for (offset, member) in ordered(members).enumerated() {
                if offset > 0 { output += "," }
                appendLineBreak(level: level + 1)
                appendString(member.key)
                output += indent == nil ? ":" : ": "
                append(member.value, level: level + 1)
            }
            if !members.isEmpty { appendLineBreak(level: level) }
            output += "}"
        }
    }

    private mutating func appendLineBreak(level: Int) {
        guard let indent else { return }
        output += "\n"
        for _ in 0..<level { output += indent }
    }

    /// 重复键之间保持原有先后。
    private func ordered(_ members: [JSONMember]) -> [JSONMember] {
        guard sortKeys else { return members }
        return members.enumerated().sorted { lhs, rhs in
            lhs.element.key == rhs.element.key
                ? lhs.offset < rhs.offset
                : lhs.element.key < rhs.element.key
        }.map(\.element)
    }

    private mutating func appendString(_ text: String) {
        output += "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": output += "\\\""
            case "\\": output += "\\\\"
            case "\u{08}": output += "\\b"
            case "\u{0C}": output += "\\f"
            case "\n": output += "\\n"
            case "\r": output += "\\r"
            case "\t": output += "\\t"
            default:
                if scalar.value < 0x20 || (escapeNonASCII && scalar.value > 0x7E) {
                    for unit in UTF16.encode(scalar)! { output += String(format: "\\u%04x", unit) }
                } else {
                    output.unicodeScalars.append(scalar)
                }
            }
        }
        output += "\""
    }
}
