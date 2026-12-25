import Foundation

/// YAML/JSON 转换工具共享的标量解析工具（引号、数字规范化、纯量类型推断）。
enum YAMLJSONSupport {

    static func isDigit(_ ch: Character) -> Bool {
        ch >= "0" && ch <= "9"
    }

    static func hexValue(_ ch: Character) -> UInt32? {
        guard ch.unicodeScalars.count == 1, let scalar = ch.unicodeScalars.first else { return nil }
        switch scalar.value {
        case 0x30...0x39: return scalar.value - 0x30
        case 0x41...0x46: return scalar.value - 0x41 + 10
        case 0x61...0x66: return scalar.value - 0x61 + 10
        default: return nil
        }
    }

    /// 解析 `digits` 位十六进制转义；高代理后紧跟低代理的 `\u` 转义时合并成一个码点。
    static func parseHexScalar(
        _ chars: [Character],
        at start: Int,
        digits: Int,
        line: Int,
        column: Int
    ) throws -> (scalar: Unicode.Scalar, next: Int) {
        var (value, next) = try parseHex(chars, at: start, digits: digits, line: line, column: column)
        if digits == 4, (0xD800...0xDBFF).contains(value),
           next + 1 < chars.count, chars[next] == "\\", chars[next + 1] == "u" {
            let low = try parseHex(chars, at: next + 2, digits: 4, line: line, column: column)
            if (0xDC00...0xDFFF).contains(low.value) {
                value = 0x10000 + ((value - 0xD800) << 10) + (low.value - 0xDC00)
                next = low.next
            }
        }
        guard let scalar = Unicode.Scalar(value) else {
            throw YAMLToJSONLogic.ParseError(message: "无效的 Unicode 码点", line: line, column: max(1, column))
        }
        return (scalar, next)
    }

    private static func parseHex(
        _ chars: [Character],
        at start: Int,
        digits: Int,
        line: Int,
        column: Int
    ) throws -> (value: UInt32, next: Int) {
        var value: UInt32 = 0
        var i = start
        for _ in 0..<digits {
            guard i < chars.count, let digit = hexValue(chars[i]) else {
                throw YAMLToJSONLogic.ParseError(message: "无效的十六进制转义", line: line, column: max(1, column))
            }
            value = value * 16 + digit
            i += 1
        }
        return (value, i)
    }

    /// 解析从 `start` 开始的单引号或双引号字符串，返回解码后的值与结束位置（闭合引号之后）。
    static func parseQuoted(
        _ chars: [Character],
        start: Int,
        line: Int,
        columnBase: Int
    ) throws -> (value: String, end: Int) {
        guard start < chars.count else {
            throw YAMLToJSONLogic.ParseError(message: "字符串未闭合", line: line, column: max(1, columnBase + start))
        }
        let quote = chars[start]
        guard quote == "'" || quote == "\"" else {
            throw YAMLToJSONLogic.ParseError(message: "期望引号字符串", line: line, column: max(1, columnBase + start))
        }
        var i = start + 1
        if quote == "'" {
            var result = ""
            while i < chars.count {
                let ch = chars[i]
                if ch == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" {
                        result.append("'")
                        i += 2
                        continue
                    }
                    return (result, i + 1)
                }
                result.append(ch)
                i += 1
            }
            throw YAMLToJSONLogic.ParseError(message: "单引号字符串未闭合", line: line, column: max(1, columnBase + start))
        }
        var result = ""
        while i < chars.count {
            let ch = chars[i]
            if ch == "\"" {
                return (result, i + 1)
            }
            if ch == "\\" {
                i += 1
                guard i < chars.count else {
                    throw YAMLToJSONLogic.ParseError(message: "双引号字符串未闭合", line: line, column: max(1, columnBase + start))
                }
                let esc = chars[i]
                switch esc {
                case "\"":
                    result.append("\"")
                    i += 1
                case "\\":
                    result.append("\\")
                    i += 1
                case "/":
                    result.append("/")
                    i += 1
                case "0":
                    result.append("\0")
                    i += 1
                case "a":
                    result.append("\u{07}")
                    i += 1
                case "b":
                    result.append("\u{08}")
                    i += 1
                case "t", "\t":
                    result.append("\t")
                    i += 1
                case "n":
                    result.append("\n")
                    i += 1
                case "v":
                    result.append("\u{0B}")
                    i += 1
                case "f":
                    result.append("\u{0C}")
                    i += 1
                case "r":
                    result.append("\r")
                    i += 1
                case "e":
                    result.append("\u{1B}")
                    i += 1
                case " ":
                    result.append(" ")
                    i += 1
                case "N":
                    result.append("\u{85}")
                    i += 1
                case "_":
                    result.append("\u{A0}")
                    i += 1
                case "L":
                    result.append("\u{2028}")
                    i += 1
                case "P":
                    result.append("\u{2029}")
                    i += 1
                case "x":
                    let parsed = try parseHexScalar(chars, at: i + 1, digits: 2, line: line, column: columnBase + i)
                    result.unicodeScalars.append(parsed.scalar)
                    i = parsed.next
                case "u":
                    let parsed = try parseHexScalar(chars, at: i + 1, digits: 4, line: line, column: columnBase + i)
                    result.unicodeScalars.append(parsed.scalar)
                    i = parsed.next
                case "U":
                    let parsed = try parseHexScalar(chars, at: i + 1, digits: 8, line: line, column: columnBase + i)
                    result.unicodeScalars.append(parsed.scalar)
                    i = parsed.next
                default:
                    throw YAMLToJSONLogic.ParseError(message: "无效的转义序列 \\\(esc)", line: line, column: max(1, columnBase + i))
                }
                continue
            }
            result.append(ch)
            i += 1
        }
        throw YAMLToJSONLogic.ParseError(message: "双引号字符串未闭合", line: line, column: max(1, columnBase + start))
    }

    /// 把 YAML 纯量文本按核心模式推断为 null / bool / number / string。
    static func scalarFromPlain(_ text: String) -> JSONValue {
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        if trimmed.isEmpty { return .null }
        let lower = trimmed.lowercased()
        if trimmed == "~" || lower == "null" { return .null }
        if lower == "true" { return .bool(true) }
        if lower == "false" { return .bool(false) }
        if let number = normalizeNumber(trimmed) {
            return .number(number)
        }
        return .string(trimmed)
    }

    /// 把 YAML 数字写法规范化为合法的 JSON 数字字面量；不是数字则返回 nil。
    static func normalizeNumber(_ text: String) -> String? {
        let chars = Array(text)
        guard !chars.isEmpty else { return nil }
        var i = 0
        var negative = false
        if chars[i] == "+" {
            i += 1
        } else if chars[i] == "-" {
            negative = true
            i += 1
        }
        guard i < chars.count else { return nil }
        let bodyChars = Array(chars[i...])
        let body = String(bodyChars)
        let lowerBody = body.lowercased()
        if lowerBody == ".inf" || lowerBody == ".nan" {
            return nil
        }
        if lowerBody.hasPrefix("0x") {
            let digits = String(bodyChars.dropFirst(2)).replacingOccurrences(of: "_", with: "")
            guard !digits.isEmpty, digits.allSatisfy({ hexValue($0) != nil }) else { return nil }
            guard let value = UInt64(digits, radix: 16) else { return nil }
            return negative ? "-\(value)" : "\(value)"
        }
        if lowerBody.hasPrefix("0o") {
            let digits = String(bodyChars.dropFirst(2)).replacingOccurrences(of: "_", with: "")
            guard !digits.isEmpty, digits.allSatisfy({ $0 >= "0" && $0 <= "7" }) else { return nil }
            guard let value = UInt64(digits, radix: 8) else { return nil }
            return negative ? "-\(value)" : "\(value)"
        }
        let cleaned = body.replacingOccurrences(of: "_", with: "")
        let cc = Array(cleaned)
        guard !cc.isEmpty else { return nil }
        var idx = 0
        while idx < cc.count && isDigit(cc[idx]) { idx += 1 }
        let intDigitCount = idx
        var hasDot = false
        var hasExp = false
        if idx < cc.count && cc[idx] == "." {
            hasDot = true
            idx += 1
            while idx < cc.count && isDigit(cc[idx]) { idx += 1 }
        }
        if idx < cc.count && (cc[idx] == "e" || cc[idx] == "E") {
            hasExp = true
            idx += 1
            if idx < cc.count && (cc[idx] == "+" || cc[idx] == "-") { idx += 1 }
            let expStart = idx
            while idx < cc.count && isDigit(cc[idx]) { idx += 1 }
            if idx == expStart { return nil }
        }
        guard idx == cc.count else { return nil }
        if intDigitCount == 0 && !hasDot { return nil }
        let totalDigits = cc.reduce(0) { $0 + (isDigit($1) ? 1 : 0) }
        guard totalDigits > 0 else { return nil }

        if !hasDot && !hasExp {
            let stripped = String(cleaned.drop(while: { $0 == "0" }))
            let normalized = stripped.isEmpty ? "0" : stripped
            return negative ? "-" + normalized : normalized
        }

        var mantissaPart = cleaned
        var exponentPart = ""
        if let expRange = cleaned.range(of: "e", options: .caseInsensitive) {
            mantissaPart = String(cleaned[..<expRange.lowerBound])
            var rawExp = String(cleaned[expRange.lowerBound...])
            rawExp.removeFirst()
            if rawExp.hasPrefix("+") { rawExp.removeFirst() }
            exponentPart = "e" + rawExp
        }
        var intPart = mantissaPart
        var fracPart: String? = nil
        if let dotIndex = mantissaPart.firstIndex(of: ".") {
            intPart = String(mantissaPart[..<dotIndex])
            fracPart = String(mantissaPart[mantissaPart.index(after: dotIndex)...])
        }
        if intPart.isEmpty { intPart = "0" }
        let strippedInt = String(intPart.drop(while: { $0 == "0" }))
        intPart = strippedInt.isEmpty ? "0" : strippedInt
        var result = intPart
        if let fracPart {
            result += "." + (fracPart.isEmpty ? "0" : fracPart)
        }
        result += exponentPart
        if negative { result = "-" + result }
        return result
    }
}
