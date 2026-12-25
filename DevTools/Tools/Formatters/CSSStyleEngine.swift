import Foundation

/// CSS / LESS / SCSS 共用的样式词法 token。
enum StyleToken: Equatable {
    case word(String)
    case string(String)
    case punct(Character)
    case comment(String, isLine: Bool)
}

/// CSS 系词法分析器：字符串、注释（块注释 + 可选的行注释）、嵌套块、插值与 `url(...)`。
struct StyleLexer {
    let chars: [Character]
    let lineComments: Bool
    var i: Int = 0
    var parenDepth: Int = 0

    private static let punctSet: Set<Character> = [
        "{", "}", ";", ":", ",", "(", ")", "[", "]", ">", "+", "~", "=", "!"
    ]

    init(_ input: String, lineComments: Bool) {
        self.chars = Array(input)
        self.lineComments = lineComments
    }

    private var n: Int { chars.count }

    private func peek(_ offset: Int) -> Character? {
        let idx = i + offset
        return idx < n ? chars[idx] : nil
    }

    mutating func tokenize() throws -> [StyleToken] {
        var tokens: [StyleToken] = []
        while i < n {
            let c = chars[i]
            if c.isWhitespace {
                i += 1
                continue
            }
            if c == "/", peek(1) == "*" {
                let start = i
                i += 2
                var closed = false
                while i < n {
                    if chars[i] == "*", peek(1) == "/" {
                        i += 2
                        closed = true
                        break
                    }
                    i += 1
                }
                guard closed else {
                    throw FormatterError.malformed("块注释未闭合（缺少 */）")
                }
                tokens.append(.comment(String(chars[start..<i]), isLine: false))
                continue
            }
            if lineComments, c == "/", peek(1) == "/", parenDepth == 0, i == 0 || chars[i - 1] != ":" {
                let start = i
                i += 2
                while i < n, !chars[i].isNewline { i += 1 }
                tokens.append(.comment(String(chars[start..<i]), isLine: true))
                continue
            }
            if c == "\"" || c == "'" {
                tokens.append(.string(try scanString()))
                continue
            }
            if (c == "#" || c == "@"), peek(1) == "{" {
                tokens.append(.word(try consumeInterpolation()))
                continue
            }
            if StyleLexer.punctSet.contains(c) {
                if c == "(" { parenDepth += 1 }
                if c == ")" { parenDepth = max(0, parenDepth - 1) }
                tokens.append(.punct(c))
                i += 1
                continue
            }

            var word = ""
            while i < n {
                let ch = chars[i]
                if ch.isWhitespace { break }
                if ch == "\"" || ch == "'" { break }
                if StyleLexer.punctSet.contains(ch) { break }
                if ch == "/", peek(1) == "*" { break }
                if lineComments, ch == "/", peek(1) == "/", parenDepth == 0, i == 0 || chars[i - 1] != ":" {
                    break
                }
                if (ch == "#" || ch == "@"), peek(1) == "{" {
                    word += try consumeInterpolation()
                    continue
                }
                word.append(ch)
                i += 1
            }
            if word.isEmpty {
                word.append(chars[i])
                i += 1
            }
            if word.lowercased() == "url", i < n, chars[i] == "(" {
                word += try consumeBalancedParens()
            }
            tokens.append(.word(word))
        }
        return tokens
    }

    private mutating func scanString() throws -> String {
        let start = i
        let quote = chars[i]
        i += 1
        while i < n {
            let c = chars[i]
            if c == "\\" {
                i += 2
                continue
            }
            if c == quote {
                i += 1
                return String(chars[start..<i])
            }
            if c.isNewline {
                throw FormatterError.malformed("字符串未闭合")
            }
            i += 1
        }
        throw FormatterError.malformed("字符串未闭合")
    }

    /// 从 `#` 或 `@` 开始，消费 `#{...}` / `@{...}` 插值（支持嵌套与引号）。
    private mutating func consumeInterpolation() throws -> String {
        let start = i
        i += 2
        var depth = 1
        var quote: Character?
        while i < n {
            let c = chars[i]
            if let q = quote {
                if c == "\\" { i += 2; continue }
                if c == q { quote = nil }
                i += 1
                continue
            }
            if c == "\"" || c == "'" {
                quote = c
                i += 1
                continue
            }
            if c == "{" { depth += 1 }
            if c == "}" {
                depth -= 1
                if depth == 0 {
                    i += 1
                    return String(chars[start..<i])
                }
            }
            i += 1
        }
        throw FormatterError.malformed("插值表达式未闭合")
    }

    /// 从 `(` 开始消费到配对的 `)`，支持引号与嵌套。
    private mutating func consumeBalancedParens() throws -> String {
        let start = i
        i += 1
        var depth = 1
        var quote: Character?
        while i < n {
            let c = chars[i]
            if let q = quote {
                if c == "\\" { i += 2; continue }
                if c == q { quote = nil }
                i += 1
                continue
            }
            if c == "\"" || c == "'" {
                quote = c
                i += 1
                continue
            }
            if c == "(" { depth += 1 }
            if c == ")" {
                depth -= 1
                if depth == 0 {
                    i += 1
                    return String(chars[start..<i])
                }
            }
            i += 1
        }
        throw FormatterError.malformed("圆括号未闭合")
    }
}

/// 样式表美化 / 压缩引擎（CSS / LESS / SCSS 共用，差异仅在 `//` 行注释开关）。
enum CSSStyleEngine {

    private static let logicalKeywords: Set<String> = ["and", "or", "not", "only", "when", "if", "else"]

    static func beautify(_ input: String, options: FormatterOptions, lineComments: Bool) throws -> String {
        try FormatterText.requireNonEmpty(input)
        var lexer = StyleLexer(input, lineComments: lineComments)
        let tokens = try lexer.tokenize()
        let unit = options.indent.unit

        var lines: [String] = []
        var indent = 0
        var buffer: [StyleToken] = []
        var parenDepth = 0
        var bracketDepth = 0

        func prefix() -> String {
            String(repeating: unit, count: indent)
        }

        for tok in tokens {
            switch tok {
            case .comment(let raw, _):
                if buffer.isEmpty {
                    lines.append(prefix() + raw)
                } else {
                    buffer.append(tok)
                }

            case .punct(let c):
                switch c {
                case "(":
                    parenDepth += 1
                    buffer.append(tok)
                case ")":
                    parenDepth = max(0, parenDepth - 1)
                    buffer.append(tok)
                case "[":
                    bracketDepth += 1
                    buffer.append(tok)
                case "]":
                    bracketDepth = max(0, bracketDepth - 1)
                    buffer.append(tok)
                case "{":
                    if parenDepth > 0 || bracketDepth > 0 {
                        buffer.append(tok)
                    } else {
                        let prelude = formatTokens(buffer, selectorContext: true).trimmingCharacters(in: .whitespaces)
                        if prelude.isEmpty {
                            lines.append(prefix() + "{")
                        } else {
                            lines.append(prefix() + prelude + " {")
                        }
                        buffer.removeAll()
                        indent += 1
                    }
                case "}":
                    if parenDepth > 0 || bracketDepth > 0 {
                        buffer.append(tok)
                    } else {
                        if !buffer.isEmpty {
                            let decl = formatTokens(buffer, selectorContext: false)
                            if !decl.isEmpty {
                                lines.append(prefix() + decl + ";")
                            }
                            buffer.removeAll()
                        }
                        guard indent > 0 else {
                            throw FormatterError.malformed("多余的 }")
                        }
                        indent -= 1
                        lines.append(prefix() + "}")
                    }
                case ";":
                    if parenDepth > 0 || bracketDepth > 0 {
                        buffer.append(tok)
                    } else {
                        let decl = formatTokens(buffer, selectorContext: false)
                        if !decl.isEmpty {
                            lines.append(prefix() + decl + ";")
                        }
                        buffer.removeAll()
                    }
                default:
                    buffer.append(tok)
                }

            case .word, .string:
                buffer.append(tok)
            }
        }

        if parenDepth != 0 { throw FormatterError.malformed("圆括号未闭合") }
        if bracketDepth != 0 { throw FormatterError.malformed("方括号未闭合") }
        if !buffer.isEmpty {
            let decl = formatTokens(buffer, selectorContext: false)
            if !decl.isEmpty {
                lines.append(prefix() + decl + ";")
            }
        }
        if indent != 0 {
            throw FormatterError.malformed("花括号未闭合")
        }
        return lines.joined(separator: "\n")
    }

    static func minify(_ input: String, lineComments: Bool) throws -> String {
        try FormatterText.requireNonEmpty(input)
        var lexer = StyleLexer(input, lineComments: lineComments)
        let tokens = try lexer.tokenize()

        var out = ""
        var prev: StyleToken?
        var prevPrev: StyleToken?
        var braceDepth = 0
        var parenDepth = 0

        func trimTrailingSpace() {
            while out.last == " " { out.removeLast() }
        }

        for tok in tokens {
            switch tok {
            case .comment:
                continue

            case .word(let w):
                if let p = prev {
                    switch p {
                    case .word, .string:
                        out += " "
                    case .comment:
                        out += " "
                    case .punct(let c):
                        switch c {
                        case ")", "]":
                            if !startsCompoundSelector(w, selectorContext: true) { out += " " }
                        case ",":
                            break
                        default:
                            break
                        }
                    }
                }
                out += w

            case .string(let s):
                if let p = prev {
                    switch p {
                    case .word, .string:
                        out += " "
                    case .punct(let c):
                        if c == ")" || c == "]" { out += " " }
                    default:
                        break
                    }
                }
                out += s

            case .punct(let c):
                switch c {
                case "(":
                    if let p = prev, case .word(let w) = p {
                        let lower = w.lowercased()
                        let pseudo: Bool = {
                            if let pp = prevPrev, case .punct(":") = pp { return true }
                            return false
                        }()
                        if w.hasPrefix("@") || (logicalKeywords.contains(lower) && !pseudo) {
                            out += " "
                        }
                    }
                    out += "("
                    parenDepth += 1
                case ")":
                    trimTrailingSpace()
                    out += ")"
                    parenDepth = max(0, parenDepth - 1)
                case "[":
                    out += "["
                case "]":
                    trimTrailingSpace()
                    out += "]"
                case ",":
                    trimTrailingSpace()
                    out += ","
                case ":":
                    trimTrailingSpace()
                    out += ":"
                case ";":
                    trimTrailingSpace()
                    out += ";"
                case "{":
                    trimTrailingSpace()
                    out += "{"
                    braceDepth += 1
                case "}":
                    trimTrailingSpace()
                    if out.last == ";" { out.removeLast() }
                    out += "}"
                    braceDepth -= 1
                    if braceDepth < 0 { throw FormatterError.malformed("多余的 }") }
                case "!", ">", "+", "~", "=":
                    trimTrailingSpace()
                    out.append(c)
                default:
                    out.append(c)
                }
            }
            prevPrev = prev
            prev = tok
        }

        if braceDepth != 0 { throw FormatterError.malformed("花括号未闭合") }
        if parenDepth != 0 { throw FormatterError.malformed("圆括号未闭合") }
        return out
    }

    // MARK: - 行内格式化

    private static func startsCompoundSelector(_ word: String, selectorContext: Bool) -> Bool {
        guard selectorContext, let first = word.first else { return false }
        return ".#[&*".contains(first)
    }

    private static func formatTokens(_ tokens: [StyleToken], selectorContext: Bool) -> String {
        var out = ""
        let atRule: Bool = {
            if case .word(let w) = tokens.first { return w.hasPrefix("@") }
            return false
        }()
        var parenDepth = 0
        var bracketDepth = 0

        func ensureSpace() {
            if let last = out.last, last != " ", last != "\n" {
                out.append(" ")
            }
        }
        func trimTrailingSpace() {
            while out.last == " " { out.removeLast() }
        }

        for (idx, tok) in tokens.enumerated() {
            let prev: StyleToken? = idx > 0 ? tokens[idx - 1] : nil

            switch tok {
            case .comment(let raw, _):
                if !out.isEmpty { ensureSpace() }
                out += raw
                out += " "

            case .string(let raw), .word(let raw):
                if let p = prev {
                    switch p {
                    case .word, .string:
                        ensureSpace()
                    case .comment:
                        ensureSpace()
                    case .punct(let c):
                        switch c {
                        case ")", "]":
                            if selectorContext {
                                if !startsCompoundSelector(raw, selectorContext: true) {
                                    ensureSpace()
                                }
                            } else {
                                ensureSpace()
                            }
                        case ":":
                            if !selectorContext { ensureSpace() }
                        case ",":
                            ensureSpace()
                        case "!", "(", "[":
                            break
                        case "=":
                            if !(selectorContext && bracketDepth > 0) { ensureSpace() }
                        case ">", "+", "~":
                            ensureSpace()
                        default:
                            ensureSpace()
                        }
                    }
                }
                out += raw

            case .punct(let c):
                switch c {
                case "(":
                    if let p = prev, case .word(let w) = p {
                        let lower = w.lowercased()
                        let isPseudoName: Bool = {
                            if idx >= 2, case .punct(":") = tokens[idx - 2], selectorContext { return true }
                            return false
                        }()
                        if w.hasPrefix("@") || (logicalKeywords.contains(lower) && !isPseudoName) {
                            ensureSpace()
                        }
                    } else if let p = prev, case .punct(let pc) = p, [">", "+", "~", "=", ","].contains(pc) {
                        ensureSpace()
                    }
                    out += "("
                    parenDepth += 1

                case ")":
                    trimTrailingSpace()
                    out += ")"
                    parenDepth = max(0, parenDepth - 1)

                case "[":
                    out += "["
                    bracketDepth += 1

                case "]":
                    trimTrailingSpace()
                    out += "]"
                    bracketDepth = max(0, bracketDepth - 1)

                case ",":
                    trimTrailingSpace()
                    out += ", "

                case ":":
                    trimTrailingSpace()
                    if selectorContext {
                        if atRule && parenDepth > 0 {
                            out += ": "
                        } else {
                            out += ":"
                        }
                    } else {
                        out += ": "
                    }

                case ";":
                    trimTrailingSpace()
                    out += "; "

                case ">", "+", "~":
                    trimTrailingSpace()
                    ensureSpace()
                    out.append(c)
                    out += " "

                case "=":
                    if selectorContext && bracketDepth > 0 {
                        trimTrailingSpace()
                        out.append("=")
                    } else {
                        trimTrailingSpace()
                        ensureSpace()
                        out.append("=")
                        out += " "
                    }

                case "!":
                    trimTrailingSpace()
                    ensureSpace()
                    out.append("!")

                default:
                    out.append(c)
                }
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
}
