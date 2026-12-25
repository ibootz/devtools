import Foundation

/// PHP 字面量（数组/标量）转 JSON。
/// 支持：
/// - `[...]` 与 `array(...)`（可嵌套、可尾随逗号、可空）；
/// - 单引号字符串（仅 `\\` 与 `\'` 转义）、双引号字符串（\n \r \t \v \e \f \\ \$ \" \xHH \u{XXXX} 八进制）；
/// - 整数（十进制、`0x` 十六进制，可带正负号）、浮点数（含 `.5`、`1.`、指数形式）、true/false/null（不区分大小写）；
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
        let value = try parse(input)
        return JSONDocument.serialize(value, indent: options.prettyPrinted ? "  " : nil)
    }

    static func parse(_ input: String) throws -> JSONValue {
        var parser = PHP2JSONParser(text: input)
        return try parser.parseDocument()
    }
}

// MARK: - 解析器实现

private enum PHP2JSONKey: Equatable {
    case int(Int64)
    case string(String)
}

/// 内部按 Unicode 标量遍历（避免 Swift 把 CRLF 合并成单个 Character）。
private struct PHP2JSONParser {
    private let scalars: [Unicode.Scalar]
    private var index = 0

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
        index += 1 // 消费 '[' 或 '('

        var entries: [(key: PHP2JSONKey, value: JSONValue)] = []
        var maxIntKey: Int64? = nil

        try skipWhitespaceAndComments()
        if index < scalars.count && scalars[index] == closing {
            index += 1
            return .array([])
        }

        while true {
            let first = try parseValue()
            try skipWhitespaceAndComments()
            let key: PHP2JSONKey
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
                    autoIndex = currentMax == Int64.max ? currentMax : currentMax + 1
                } else {
                    autoIndex = 0
                }
                key = .int(autoIndex)
                maxIntKey = maxIntKey.map { max($0, autoIndex) } ?? autoIndex
                value = first
            }

            if let existing = entries.firstIndex(where: { $0.key == key }) {
                entries[existing].value = value
            } else {
                entries.append((key: key, value: value))
            }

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
        return resolveArray(entries)
    }

    private func normalizeKey(_ value: JSONValue) throws -> PHP2JSONKey {
        switch value {
        case .number(let raw):
            if let intValue = Int64(raw) { return .int(intValue) }
            // PHP 把浮点键向零截断成整数；超出 Int64 范围时 exactly 返回 nil。
            if let doubleValue = Double(raw), let intValue = Int64(exactly: doubleValue.rounded(.towardZero)) {
                return .int(intValue)
            }
            throw PHP2JSONLogic.ParseError.invalidSyntax("无效的数组键 '\(raw)'", offset: index)
        case .string(let text):
            return normalizeKeyString(text)
        case .bool(let flag):
            return .int(flag ? 1 : 0)
        case .null:
            return .string("")
        default:
            throw PHP2JSONLogic.ParseError.invalidSyntax("数组键必须是整数或字符串", offset: index)
        }
    }

    /// PHP 会把规范整数形式的字符串键（如 "0"、"-5"）转成整数键。
    private func normalizeKeyString(_ text: String) -> PHP2JSONKey {
        if let intValue = Int64(text), String(intValue) == text {
            return .int(intValue)
        }
        return .string(text)
    }

    private func resolveArray(_ entries: [(key: PHP2JSONKey, value: JSONValue)]) -> JSONValue {
        var isList = true
        for (offset, entry) in entries.enumerated() {
            guard case .int(let key) = entry.key, key == Int64(offset) else {
                isList = false
                break
            }
        }
        if isList {
            return .array(entries.map { $0.value })
        }
        var members: [JSONMember] = []
        for entry in entries {
            let keyString: String
            switch entry.key {
            case .int(let intKey): keyString = String(intKey)
            case .string(let stringKey): keyString = stringKey
            }
            if let existing = members.firstIndex(where: { $0.key == keyString }) {
                members[existing].value = entry.value
            } else {
                members.append(JSONMember(key: keyString, value: entry.value))
            }
        }
        return .object(members)
    }

    // MARK: 数字

    private mutating func parseNumber() throws -> JSONValue {
        let start = index
        var raw = ""
        if index < scalars.count && (scalars[index] == "-" || scalars[index] == "+") {
            raw.unicodeScalars.append(scalars[index])
            index += 1
        }

        // 十六进制：0x / 0X
        if index + 1 < scalars.count && scalars[index] == "0"
            && (scalars[index + 1] == "x" || scalars[index + 1] == "X") {
            let negative = raw.hasPrefix("-")
            index += 2
            var hexDigits = ""
            while index < scalars.count, hexValue(scalars[index]) != nil {
                hexDigits.unicodeScalars.append(scalars[index])
                index += 1
            }
            guard !hexDigits.isEmpty, let unsignedValue = UInt64(hexDigits, radix: 16) else {
                throw PHP2JSONLogic.ParseError.invalidSyntax("无效的十六进制数字", offset: start)
            }
            if negative {
                if unsignedValue <= UInt64(Int64.max) {
                    return .number(String(-Int64(unsignedValue)))
                }
                let doubleValue = -Double(unsignedValue)
                guard doubleValue.isFinite else {
                    throw PHP2JSONLogic.ParseError.invalidSyntax("数字超出范围", offset: start)
                }
                return .number(String(doubleValue))
            }
            if unsignedValue <= UInt64(Int64.max) {
                return .number(String(Int64(unsignedValue)))
            }
            let doubleValue = Double(unsignedValue)
            guard doubleValue.isFinite else {
                throw PHP2JSONLogic.ParseError.invalidSyntax("数字超出范围", offset: start)
            }
            return .number(String(doubleValue))
        }

        var sawDigit = false
        while index < scalars.count && scalars[index] >= "0" && scalars[index] <= "9" {
            raw.unicodeScalars.append(scalars[index])
            index += 1
            sawDigit = true
        }
        var isFloat = false
        if index < scalars.count && scalars[index] == "." {
            isFloat = true
            raw.unicodeScalars.append(".")
            index += 1
            while index < scalars.count && scalars[index] >= "0" && scalars[index] <= "9" {
                raw.unicodeScalars.append(scalars[index])
                index += 1
                sawDigit = true
            }
        }
        guard sawDigit else {
            throw PHP2JSONLogic.ParseError.invalidSyntax("无效的数字", offset: start)
        }
        if index < scalars.count && (scalars[index] == "e" || scalars[index] == "E") {
            var exponent = ""
            exponent.unicodeScalars.append(scalars[index])
            index += 1
            if index < scalars.count && (scalars[index] == "+" || scalars[index] == "-") {
                exponent.unicodeScalars.append(scalars[index])
                index += 1
            }
            var exponentDigits = 0
            while index < scalars.count && scalars[index] >= "0" && scalars[index] <= "9" {
                exponent.unicodeScalars.append(scalars[index])
                index += 1
                exponentDigits += 1
            }
            guard exponentDigits > 0 else {
                throw PHP2JSONLogic.ParseError.invalidSyntax("指数部分缺少数字", offset: start)
            }
            raw += exponent
            isFloat = true
        }

        if isFloat {
            var normalized = raw
            if normalized.hasPrefix("+") { normalized.removeFirst() }
            if normalized.hasSuffix(".") { normalized += "0" }
            guard let doubleValue = Double(normalized), doubleValue.isFinite else {
                throw PHP2JSONLogic.ParseError.invalidSyntax("无效的数字 '\(raw)'", offset: start)
            }
            return .number(String(doubleValue))
        }

        let digitsOnly = raw.hasPrefix("+") ? String(raw.dropFirst()) : raw
        if let intValue = Int64(digitsOnly) {
            return .number(String(intValue))
        }
        guard let doubleValue = Double(digitsOnly), doubleValue.isFinite else {
            throw PHP2JSONLogic.ParseError.invalidSyntax("数字超出范围 '\(raw)'", offset: start)
        }
        return .number(String(doubleValue))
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

    private mutating func parseDoubleQuotedString() throws -> String {
        let start = index
        index += 1 // 跳过起始双引号
        var result = ""
        while index < scalars.count {
            let c = scalars[index]
            if c == "\"" {
                index += 1
                return result
            }
            if c == "\\" {
                let escapeOffset = index
                index += 1
                guard index < scalars.count else {
                    throw PHP2JSONLogic.ParseError.invalidSyntax("转义序列不完整", offset: escapeOffset)
                }
                let escape = scalars[index]
                index += 1
                switch escape {
                case "n": result.unicodeScalars.append("\n")
                case "r": result.unicodeScalars.append("\r")
                case "t": result.unicodeScalars.append("\t")
                case "v": result.unicodeScalars.append("\u{0B}")
                case "e": result.unicodeScalars.append("\u{1B}")
                case "f": result.unicodeScalars.append("\u{0C}")
                case "\\": result.unicodeScalars.append("\\")
                case "$": result.unicodeScalars.append("$")
                case "\"": result.unicodeScalars.append("\"")
                case "x":
                    var digits = ""
                    while digits.unicodeScalars.count < 2, index < scalars.count, hexValue(scalars[index]) != nil {
                        digits.unicodeScalars.append(scalars[index])
                        index += 1
                    }
                    if digits.isEmpty {
                        result += "\\x"
                    } else if let value = UInt32(digits, radix: 16), let scalar = Unicode.Scalar(value) {
                        result.unicodeScalars.append(scalar)
                    } else {
                        result += "\\x" + digits
                    }
                case "u":
                    if index < scalars.count && scalars[index] == "{" {
                        let braceOffset = index
                        index += 1
                        var digits = ""
                        while index < scalars.count && scalars[index] != "}" && digits.unicodeScalars.count < 8 {
                            digits.unicodeScalars.append(scalars[index])
                            index += 1
                        }
                        if index < scalars.count, scalars[index] == "}", !digits.isEmpty,
                           let value = UInt32(digits, radix: 16), let scalar = Unicode.Scalar(value) {
                            index += 1
                            result.unicodeScalars.append(scalar)
                        } else {
                            throw PHP2JSONLogic.ParseError.invalidSyntax("无效的 \\u{...} 转义", offset: braceOffset)
                        }
                    } else {
                        result += "\\u"
                    }
                case "0"..."7":
                    var octal = String(escape)
                    while octal.unicodeScalars.count < 3, index < scalars.count,
                          scalars[index] >= "0", scalars[index] <= "7" {
                        octal.unicodeScalars.append(scalars[index])
                        index += 1
                    }
                    if let value = UInt32(octal, radix: 8) {
                        let byteValue = value & 0xFF
                        if let scalar = Unicode.Scalar(byteValue) {
                            result.unicodeScalars.append(scalar)
                        }
                    }
                default:
                    // PHP 对未知转义保留反斜杠本身
                    result.unicodeScalars.append("\\")
                    result.unicodeScalars.append(escape)
                }
                continue
            }
            result.unicodeScalars.append(c)
            index += 1
        }
        throw PHP2JSONLogic.ParseError.invalidSyntax("双引号字符串未终止", offset: start)
    }
}
