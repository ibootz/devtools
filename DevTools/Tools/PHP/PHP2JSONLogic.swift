import Foundation

/// PHP 字面量（数组/标量）转 JSON。
/// 支持：
/// - `[...]` 与 `array(...)`（可嵌套、可尾随逗号、可空）；
/// - 单引号字符串（仅 `\\` 与 `\'` 转义）、双引号字符串（\n \r \t \v \e \f \\ \$ \" \xHH \u{XXXX} 八进制）；
///   `\xHH` 与八进制转义写入的是字节，整个字符串须为合法 UTF-8；
/// - 整数（十进制、`0x` 十六进制、`0b` 二进制、`0` 或 `0o` 开头的八进制，可带正负号）、
///   浮点数（含 `.5`、`1.`、指数形式）、数字分隔符 `_`、true/false/null（不区分大小写）；
/// - `//`、`#`、`/* ... */` 注释；
/// - 可选的 `<?php` / `<?` 前缀与 `?>` 后缀；
/// - 键：整数键、字符串键（规范整数形式的字符串按 PHP 规则转成整数键）；未写键的元素按 PHP 规则自动取下一个整数下标；
/// - 输出：键恰好为 0..<n 的连续整数时输出 JSON 数组，否则输出 JSON 对象（键转字符串）。
enum PHP2JSONLogic {
    struct Options: Equatable {
        var prettyPrinted: Bool

        init(prettyPrinted: Bool = true) {
            self.prettyPrinted = prettyPrinted
        }
    }

    enum ParseError: LocalizedError, Equatable {
        case emptyInput
        /// offset 为按 Unicode 标量计数的偏移（从 0 起）。
        case invalidSyntax(String, offset: Int)

        var errorDescription: String? {
            switch self {
            case .emptyInput:
                return "PHP 输入为空"
            case .invalidSyntax(let message, let offset):
                return "PHP 语法错误：\(message)（偏移 \(offset)）"
            }
        }
    }

    static func convert(_ input: String, options: Options = Options()) throws -> String {
        try DeepStack.run {
            let value = try parse(input)
            return JSONDocument.serialize(value, indent: options.prettyPrinted ? "  " : nil)
        }
    }

    /// 嵌套很深时，返回值的析构也要留在调用方的 `DeepStack.run` 里。
    static func parse(_ input: String) throws -> JSONValue {
        try DeepStack.run {
            var parser = PHP2JSONParser(text: input)
            return try parser.parseDocument()
        }
    }
}

// MARK: - 解析器实现

/// 内部按 Unicode 标量遍历（避免 Swift 把 CRLF 合并成单个 Character）。
private struct PHP2JSONParser {
    private let scalars: [Unicode.Scalar]
    private var index = 0
    private var depth = 0

    init(text: String) {
        scalars = Array(text.unicodeScalars)
    }

    mutating func parseDocument() throws -> JSONValue {
        try skipWhitespaceAndComments()
        guard !isAtEnd else { throw PHP2JSONLogic.ParseError.emptyInput }

        // 可选 <?php 或 <? 前缀
        if hasPrefixCaseInsensitive("<?php") {
            let after = index + 5
            let boundaryOK = after >= scalars.count
                || isWhitespaceScalar(scalars[after])
                || scalars[after] == "/"
                || scalars[after] == "#"
            if boundaryOK {
                index = after
                try skipWhitespaceAndComments()
            }
        } else if index + 1 < scalars.count && scalars[index] == "<" && scalars[index + 1] == "?" {
            index += 2
            try skipWhitespaceAndComments()
        }

        guard !isAtEnd else {
            throw PHP2JSONLogic.ParseError.invalidSyntax("缺少 PHP 值", offset: index)
        }
        let value = try parseValue()
        try skipWhitespaceAndComments()
        if index + 1 < scalars.count && scalars[index] == "?" && scalars[index + 1] == ">" {
            index += 2
            try skipWhitespaceAndComments()
        }
        guard isAtEnd else {
            throw PHP2JSONLogic.ParseError.invalidSyntax("PHP 值之后存在多余内容", offset: index)
        }
        return value
    }

    // MARK: 基础读取

    private var isAtEnd: Bool { index >= scalars.count }

    private func current() -> Unicode.Scalar? {
        index < scalars.count ? scalars[index] : nil
    }

    private func isWhitespaceScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x20, 0x09, 0x0A, 0x0D, 0x0B, 0x0C:
            return true
        default:
            return false
        }
    }

    private func hasPrefixCaseInsensitive(_ prefix: String) -> Bool {
        let lowerPrefix = Array(prefix.lowercased().unicodeScalars)
        guard index + lowerPrefix.count <= scalars.count else { return false }
        for (offset, expected) in lowerPrefix.enumerated() {
            if String(scalars[index + offset]).lowercased() != String(expected) { return false }
        }
        return true
    }

    private mutating func skipWhitespaceAndComments() throws {
        while index < scalars.count {
            let c = scalars[index]
            if isWhitespaceScalar(c) {
                index += 1
                continue
            }
            if c == "/" && index + 1 < scalars.count && scalars[index + 1] == "/" {
                index += 2
                while index < scalars.count && scalars[index] != "\n" && scalars[index] != "\r" { index += 1 }
                continue
            }
            if c == "#" {
                index += 1
                while index < scalars.count && scalars[index] != "\n" && scalars[index] != "\r" { index += 1 }
                continue
            }
            if c == "/" && index + 1 < scalars.count && scalars[index + 1] == "*" {
                let start = index
                index += 2
                var closed = false
                while index + 1 < scalars.count {
                    if scalars[index] == "*" && scalars[index + 1] == "/" {
                        index += 2
                        closed = true
                        break
                    }
                    index += 1
                }
                if !closed {
                    throw PHP2JSONLogic.ParseError.invalidSyntax("块注释未闭合", offset: start)
                }
                continue
            }
            break
        }
    }

    private func isIdentifierStart(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return (value >= 0x41 && value <= 0x5A)
            || (value >= 0x61 && value <= 0x7A)
            || value == 0x5F
    }

    private func isIdentifierPart(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return isIdentifierStart(scalar) || (value >= 0x30 && value <= 0x39)
    }

    private func hexValue(_ scalar: Unicode.Scalar) -> UInt32? {
        switch scalar.value {
        case 0x30...0x39: return scalar.value - 0x30
        case 0x41...0x46: return scalar.value - 0x41 + 10
        case 0x61...0x66: return scalar.value - 0x61 + 10
        default: return nil
        }
    }

    // MARK: 值

    private mutating func parseValue() throws -> JSONValue {
        try skipWhitespaceAndComments()
        guard let c = current() else {
            throw PHP2JSONLogic.ParseError.invalidSyntax("意外的输入结束", offset: index)
        }
        switch c {
        case "[":
            return try parseArray(short: true)
        case "'":
            return .string(try parseSingleQuotedString())
        case "\"":
            return .string(try parseDoubleQuotedString())
        case "-", "+", ".":
            return try parseNumber()
        case "0"..."9":
            return try parseNumber()
        default:
            if isIdentifierStart(c) {
                return try parseIdentifierValue()
            }
            throw PHP2JSONLogic.ParseError.invalidSyntax("意外的字符 '\(c)'", offset: index)
        }
    }

    private mutating func parseIdentifierValue() throws -> JSONValue {
        let start = index
        var identifier = ""
        while index < scalars.count && isIdentifierPart(scalars[index]) {
            identifier.unicodeScalars.append(scalars[index])
            index += 1
        }
        switch identifier.lowercased() {
        case "true":
            return .bool(true)
        case "false":
            return .bool(false)
        case "null":
            return .null
        case "array":
            try skipWhitespaceAndComments()
            guard index < scalars.count, scalars[index] == "(" else {
                throw PHP2JSONLogic.ParseError.invalidSyntax("array 之后缺少 '('", offset: index)
            }
            return try parseArray(short: false)
        default:
            throw PHP2JSONLogic.ParseError.invalidSyntax("未知标识符 '\(identifier)'", offset: start)
        }
    }

    private mutating func parseArray(short: Bool) throws -> JSONValue {
        let closing: Unicode.Scalar = short ? "]" : ")"
        depth += 1
        defer { depth -= 1 }
        guard depth <= JSONDocument.maxDepth else {
            throw PHP2JSONLogic.ParseError.invalidSyntax("嵌套超过 \(JSONDocument.maxDepth) 层", offset: index)
        }
        index += 1 // 消费 '[' 或 '('

        var entries = PHPArrayBuilder()
        var maxIntKey: Int64? = nil

        try skipWhitespaceAndComments()
        if index < scalars.count && scalars[index] == closing {
            index += 1
            return .array([])
        }

        while true {
            try skipWhitespaceAndComments()
            let elementOffset = index
            let first = try parseValue()
            try skipWhitespaceAndComments()
            let key: PHPArrayKey
            let value: JSONValue
            if index + 1 < scalars.count && scalars[index] == "=" && scalars[index + 1] == ">" {
                index += 2
                key = try normalizeKey(first)
                if case .int(let intKey) = key {
                    maxIntKey = max(maxIntKey ?? intKey, intKey)
                }
                value = try parseValue()
            } else {
                let autoIndex: Int64
                if let currentMax = maxIntKey {
                    guard currentMax < Int64.max else {
                        throw PHP2JSONLogic.ParseError.invalidSyntax("无法追加元素：下一个整数键已被占用", offset: elementOffset)
                    }
                    autoIndex = currentMax + 1
                } else {
                    autoIndex = 0
                }
                key = .int(autoIndex)
                maxIntKey = autoIndex
                value = first
            }

            entries.set(key, value)

            try skipWhitespaceAndComments()
            guard index < scalars.count else {
                throw PHP2JSONLogic.ParseError.invalidSyntax("数组未闭合，缺少 '\(closing)'", offset: index)
            }
            let c = scalars[index]
            if c == "," {
                index += 1
                try skipWhitespaceAndComments()
                if index < scalars.count && scalars[index] == closing {
                    index += 1
                    break
                }
                continue
            }
            if c == closing {
                index += 1
                break
            }
            throw PHP2JSONLogic.ParseError.invalidSyntax("数组元素之间缺少逗号", offset: index)
        }
        return entries.arrayValue
    }

    private func normalizeKey(_ value: JSONValue) throws -> PHPArrayKey {
        switch value {
        case .number(let raw):
            if let intValue = Int64(raw) { return .int(intValue) }
            // PHP 把浮点键向零截断成整数；超出 Int64 范围时 exactly 返回 nil。
            if let doubleValue = Double(raw), let intValue = Int64(exactly: doubleValue.rounded(.towardZero)) {
                return .int(intValue)
            }
            throw PHP2JSONLogic.ParseError.invalidSyntax("无效的数组键 '\(raw)'", offset: index)
        case .string(let text):
            return PHPArrayKey(normalizing: text)
        case .bool(let flag):
            return .int(flag ? 1 : 0)
        case .null:
            return .string(ExactKey(""))
        default:
            throw PHP2JSONLogic.ParseError.invalidSyntax("数组键必须是整数或字符串", offset: index)
        }
    }

    // MARK: 数字

    private mutating func parseNumber() throws -> JSONValue {
        let start = index
        var isNegative = false
        if let sign = current(), sign == "-" || sign == "+" {
            isNegative = sign == "-"
            index += 1
        }
        if let radix = consumeRadixPrefix() {
            let digits = readDigits(radix: radix)
            guard !digits.isEmpty else {
                throw PHP2JSONLogic.ParseError.invalidSyntax("无效的\(Self.radixName(radix))数字", offset: start)
            }
            return try integer(digits, radix: radix, isNegative: isNegative, start: start)
        }

        var raw = readDigits(radix: 10)
        var isFloat = false
        var hasDigits = !raw.isEmpty
        if current() == "." {
            isFloat = true
            index += 1
            let fraction = readDigits(radix: 10)
            hasDigits = hasDigits || !fraction.isEmpty
            raw = (raw.isEmpty ? "0" : raw) + "." + (fraction.isEmpty ? "0" : fraction)
        }
        guard hasDigits else {
            throw PHP2JSONLogic.ParseError.invalidSyntax("无效的数字", offset: start)
        }
        if let marker = current(), marker == "e" || marker == "E" {
            isFloat = true
            index += 1
            raw += "e"
            if let sign = current(), sign == "+" || sign == "-" {
                raw.unicodeScalars.append(sign)
                index += 1
            }
            let exponent = readDigits(radix: 10)
            guard !exponent.isEmpty else {
                throw PHP2JSONLogic.ParseError.invalidSyntax("指数部分缺少数字", offset: start)
            }
            raw += exponent
        }

        if isFloat { return try float(raw, isNegative: isNegative, start: start) }
        if raw.utf8.count > 1, raw.utf8.first == UInt8(ascii: "0") {
            guard raw.utf8.allSatisfy({ $0 < UInt8(ascii: "8") }) else {
                throw PHP2JSONLogic.ParseError.invalidSyntax("无效的八进制数字", offset: start)
            }
            return try integer(raw, radix: 8, isNegative: isNegative, start: start)
        }
        guard let value = Int64((isNegative ? "-" : "") + raw) else {
            return try float(raw, isNegative: isNegative, start: start)
        }
        if value == -Int64.max, consumeMinusOne() { return .number(String(Int64.min)) }
        return .number(String(value))
    }

    private func float(_ digits: String, isNegative: Bool, start: Int) throws -> JSONValue {
        guard let value = Double((isNegative ? "-" : "") + digits), value.isFinite else {
            throw PHP2JSONLogic.ParseError.invalidSyntax("数字超出范围", offset: start)
        }
        return .number(String(value))
    }

    /// 超出 Int64 的值与 PHP 一样转成浮点数。
    private func integer(_ digits: String, radix: Int, isNegative: Bool, start: Int) throws -> JSONValue {
        if let value = Int64(digits, radix: radix) {
            return .number(String(isNegative ? -value : value))
        }
        let value = digits.unicodeScalars.reduce(0.0) { $0 * Double(radix) + Double(hexValue($1) ?? 0) }
        guard value.isFinite else {
            throw PHP2JSONLogic.ParseError.invalidSyntax("数字超出范围", offset: start)
        }
        return .number(String(isNegative ? -value : value))
    }

    private mutating func consumeRadixPrefix() -> Int? {
        guard index + 1 < scalars.count, scalars[index] == "0" else { return nil }
        let radix: Int
        switch scalars[index + 1] {
        case "x", "X": radix = 16
        case "b", "B": radix = 2
        case "o", "O": radix = 8
        default: return nil
        }
        index += 2
        return radix
    }

    private static func radixName(_ radix: Int) -> String {
        switch radix {
        case 16: return "十六进制"
        case 8: return "八进制"
        default: return "二进制"
        }
    }

    /// 读取一段数字；分隔符 `_` 只能夹在两个数字之间。
    private mutating func readDigits(radix: Int) -> String {
        func isDigit(at position: Int) -> Bool {
            guard position < scalars.count, let value = hexValue(scalars[position]) else { return false }
            return value < radix
        }
        var digits = ""
        while true {
            if isDigit(at: index) {
                digits.unicodeScalars.append(scalars[index])
                index += 1
            } else if !digits.isEmpty, current() == "_", isDigit(at: index + 1) {
                index += 1
            } else {
                return digits
            }
        }
    }

    /// var_export 把 PHP_INT_MIN 写成 `-9223372036854775807-1`，消费其中的 `-1`。
    private mutating func consumeMinusOne() -> Bool {
        var position = index
        func skipSpaces() {
            while position < scalars.count, isWhitespaceScalar(scalars[position]) { position += 1 }
        }
        skipSpaces()
        guard position < scalars.count, scalars[position] == "-" else { return false }
        position += 1
        skipSpaces()
        guard position < scalars.count, scalars[position] == "1" else { return false }
        position += 1
        if position < scalars.count, isIdentifierPart(scalars[position]) || scalars[position] == "." { return false }
        index = position
        return true
    }

    // MARK: 字符串

    private mutating func parseSingleQuotedString() throws -> String {
        let start = index
        index += 1 // 跳过起始单引号
        var result = ""
        while index < scalars.count {
            let c = scalars[index]
            if c == "'" {
                index += 1
                return result
            }
            if c == "\\" {
                if index + 1 < scalars.count {
                    let next = scalars[index + 1]
                    if next == "\\" || next == "'" {
                        result.unicodeScalars.append(next)
                        index += 2
                        continue
                    }
                }
                result.unicodeScalars.append("\\")
                index += 1
                continue
            }
            result.unicodeScalars.append(c)
            index += 1
        }
        throw PHP2JSONLogic.ParseError.invalidSyntax("单引号字符串未终止", offset: start)
    }

    /// `\xHH` 与八进制转义产生的是字节，多个转义可以拼成一个 UTF-8 字符，所以按字节累积。
    private mutating func parseDoubleQuotedString() throws -> String {
        let start = index
        index += 1 // 跳过起始双引号
        var bytes: [UInt8] = []
        while let scalar = current() {
            index += 1
            switch scalar {
            case "\"":
                guard let text = String(strictUTF8: bytes) else {
                    throw PHP2JSONLogic.ParseError.invalidSyntax("字符串不是合法的 UTF-8", offset: start)
                }
                return text
            case "\\":
                try parseEscape(into: &bytes)
            default:
                Self.append(scalar, to: &bytes)
            }
        }
        throw PHP2JSONLogic.ParseError.invalidSyntax("双引号字符串未终止", offset: start)
    }

    /// 解析反斜杠之后的部分；index 指向反斜杠的下一个标量。
    private mutating func parseEscape(into bytes: inout [UInt8]) throws {
        guard let escape = current() else {
            throw PHP2JSONLogic.ParseError.invalidSyntax("转义序列不完整", offset: index - 1)
        }
        index += 1
        switch escape {
        case "n": bytes.append(0x0A)
        case "r": bytes.append(0x0D)
        case "t": bytes.append(0x09)
        case "v": bytes.append(0x0B)
        case "e": bytes.append(0x1B)
        case "f": bytes.append(0x0C)
        case "\\", "$", "\"":
            Self.append(escape, to: &bytes)
        case "x" where nextDigit(below: 16) != nil, "X" where nextDigit(below: 16) != nil:
            bytes.append(UInt8(truncatingIfNeeded: readEscapeDigits(radix: 16, limit: 2)))
        case "0"..."7":
            index -= 1
            bytes.append(UInt8(truncatingIfNeeded: readEscapeDigits(radix: 8, limit: 3)))
        case "u" where current() == "{":
            let braceOffset = index
            index += 1
            let digitsStart = index
            let value = readEscapeDigits(radix: 16, limit: .max)
            guard index > digitsStart, current() == "}", let scalar = Unicode.Scalar(value) else {
                throw PHP2JSONLogic.ParseError.invalidSyntax("无效的 \\u{...} 转义", offset: braceOffset)
            }
            index += 1
            Self.append(scalar, to: &bytes)
        default:
            // PHP 对未知转义保留反斜杠本身
            bytes.append(UInt8(ascii: "\\"))
            Self.append(escape, to: &bytes)
        }
    }

    private func nextDigit(below radix: UInt32) -> UInt32? {
        guard let scalar = current(), let value = hexValue(scalar), value < radix else { return nil }
        return value
    }

    /// 溢出时停在 UInt32.max，不是合法的码位。
    private mutating func readEscapeDigits(radix: UInt32, limit: Int) -> UInt32 {
        var value: UInt32 = 0
        var count = 0
        while count < limit, let digit = nextDigit(below: radix) {
            value = value > UInt32.max / (radix * 2) ? .max : value * radix + digit
            index += 1
            count += 1
        }
        return value
    }

    private static func append(_ scalar: Unicode.Scalar, to bytes: inout [UInt8]) {
        if scalar.isASCII {
            bytes.append(UInt8(scalar.value))
        } else {
            bytes.append(contentsOf: UTF8.encode(scalar)!)
        }
    }
}
