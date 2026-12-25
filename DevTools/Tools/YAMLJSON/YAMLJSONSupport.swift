import Foundation

/// YAML/JSON 转换工具共享的标量解析工具（引号、数字规范化、纯量类型推断）。
enum YAMLJSONSupport {

    static func isBlank(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t"
    }

    static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar >= "0" && scalar <= "9"
    }

    static func hexValue(_ scalar: Unicode.Scalar) -> UInt32? {
        switch scalar {
        case "0"..."9": return scalar.value - 0x30
        case "A"..."F": return scalar.value - 0x41 + 10
        case "a"..."f": return scalar.value - 0x61 + 10
        default: return nil
        }
    }

    static func text(_ scalars: ArraySlice<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }

    // MARK: - 引号字符串

    /// 解析从 `start` 处引号开始、在本行内闭合的字符串，返回解码后的值与闭合引号之后的下标。
    static func parseQuoted(
        _ scalars: [Unicode.Scalar],
        start: Int,
        line: YAMLToJSONLogic.SourceLine
    ) throws -> (value: String, end: Int) {
        let isDouble = scalars[start] == "\""
        var result = String.UnicodeScalarView()
        var position = start + 1
        while position < line.end {
            let scalar = scalars[position]
            position += 1
            if isDouble, scalar == "\\" {
                guard position < line.end else { break }
                result.append(try parseEscape(scalars, at: &position, line: line))
            } else if scalar != scalars[start] {
                result.append(scalar)
            } else if !isDouble, position < line.end, scalars[position] == "'" {
                result.append("'")
                position += 1
            } else {
                return (String(result), position)
            }
        }
        throw error("\(isDouble ? "双" : "单")引号字符串未闭合", line, at: start)
    }

    private static func error(
        _ message: String,
        _ line: YAMLToJSONLogic.SourceLine,
        at position: Int
    ) -> YAMLToJSONLogic.ParseError {
        YAMLToJSONLogic.ParseError(message: message, line: line.number, column: position - line.start + 1)
    }

    /// 解析反斜杠之后的部分；错误位置指向转义字母。
    private static func parseEscape(
        _ scalars: [Unicode.Scalar],
        at position: inout Int,
        line: YAMLToJSONLogic.SourceLine
    ) throws -> Unicode.Scalar {
        let letter = position
        position += 1
        switch scalars[letter] {
        case "\"", "\\", "/", " ", "\t": return scalars[letter]
        case "0": return "\0"
        case "a": return "\u{07}"
        case "b": return "\u{08}"
        case "t": return "\t"
        case "n": return "\n"
        case "v": return "\u{0B}"
        case "f": return "\u{0C}"
        case "r": return "\r"
        case "e": return "\u{1B}"
        case "N": return "\u{85}"
        case "_": return "\u{A0}"
        case "L": return "\u{2028}"
        case "P": return "\u{2029}"
        case "x", "u", "U": break
        default: throw error("无效的转义序列 \\\(scalars[letter])", line, at: letter)
        }

        func parseHex(digits: Int) throws -> UInt32 {
            var value: UInt32 = 0
            for _ in 0..<digits {
                guard position < line.end, let digit = hexValue(scalars[position]) else {
                    throw error("无效的十六进制转义", line, at: letter)
                }
                value = value * 16 + digit
                position += 1
            }
            return value
        }

        var value = try parseHex(digits: scalars[letter] == "x" ? 2 : scalars[letter] == "u" ? 4 : 8)
        // 高代理后紧跟低代理的 `\u` 转义时合并成一个码点
        if scalars[letter] == "u", (0xD800...0xDBFF).contains(value),
           position + 1 < line.end, scalars[position] == "\\", scalars[position + 1] == "u" {
            position += 2
            let low = try parseHex(digits: 4)
            if (0xDC00...0xDFFF).contains(low) {
                value = 0x10000 + ((value - 0xD800) << 10) + (low - 0xDC00)
            }
        }
        guard let scalar = Unicode.Scalar(value) else { throw error("无效的 Unicode 码点", line, at: letter) }
        return scalar
    }

    // MARK: - 纯量

    /// 把 YAML 纯量文本按核心模式推断为 null / bool / number / string。
    static func scalarFromPlain(_ text: String) -> JSONValue {
        switch text {
        case "", "~", "null", "Null", "NULL": return .null
        case "true", "True", "TRUE": return .bool(true)
        case "false", "False", "FALSE": return .bool(false)
        default: return normalizeNumber(text).map(JSONValue.number) ?? .string(text)
        }
    }

    /// 把 YAML 数字写法规范化为合法的 JSON 数字字面量；不是数字则返回 nil。
    /// 数字之间允许 `_` 分隔；超出 UInt64 的十六进制与八进制不转换。
    static func normalizeNumber(_ text: String) -> String? {
        var body = Array(text.unicodeScalars)[...]
        guard let first = body.first else { return nil }
        let sign = first == "-" ? "-" : ""
        if first == "-" || first == "+" { body.removeFirst() }

        if body.starts(with: ["0", "x"]) || body.starts(with: ["0", "o"]) {
            let radix = body[body.startIndex + 1] == "x" ? 16 : 8
            let digits = body.dropFirst(2).filter { $0 != "_" }
            guard digits.allSatisfy({ hexValue($0) != nil }),
                  let value = UInt64(self.text(digits[...]), radix: radix) else { return nil }
            return sign + String(value)
        }

        /// 取走开头的数字；`_` 只能出现在首个数字之后。
        func takeDigits() -> [Unicode.Scalar] {
            guard let first = body.first, isDigit(first) else { return [] }
            let run = body.prefix { isDigit($0) || $0 == "_" }
            body = body.dropFirst(run.count)
            return run.filter { $0 != "_" }
        }

        let integer = takeDigits()
        var fraction: [Unicode.Scalar]?
        if body.first == "." {
            body.removeFirst()
            fraction = takeDigits()
        }
        guard !integer.isEmpty || !(fraction ?? []).isEmpty else { return nil }
        var exponent: [Unicode.Scalar] = []
        if body.first == "e" || body.first == "E" {
            body.removeFirst()
            if let expSign = body.first, expSign == "+" || expSign == "-" {
                body.removeFirst()
                if expSign == "-" { exponent = ["-"] }
            }
            let digits = body
            body = body.drop(while: isDigit)
            guard digits.startIndex < body.startIndex else { return nil }
            exponent += digits[..<body.startIndex]
        }
        guard body.isEmpty else { return nil }

        var result = sign
        let significant = integer.drop { $0 == "0" }
        result += significant.isEmpty ? "0" : self.text(significant)
        if let fraction { result += "." + (fraction.isEmpty ? "0" : self.text(fraction[...])) }
        if !exponent.isEmpty { result += "e" + self.text(exponent[...]) }
        return result
    }
}
