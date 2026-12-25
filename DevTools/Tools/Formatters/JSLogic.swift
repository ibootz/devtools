import Foundation

enum JSKind: Equatable {
    case whitespace
    case lineComment
    case blockComment
    case string
    case template
    case regex
    case number
    case identifier
    case keyword
    case punctuator
}

struct JSToken: Equatable {
    let kind: JSKind
    let text: String
    var hasNewline: Bool = false

    init(kind: JSKind, text: String, hasNewline: Bool = false) {
        self.kind = kind
        self.text = text
        self.hasNewline = hasNewline
    }
}

/// JavaScript 词法分析器：字符串、模板字符串、正则字面量、注释、数字、标识符/关键字、运算符。
struct JSTokenizer {
    let chars: [Character]
    var i: Int = 0

    static let keywordSet: Set<String> = [
        "async", "await", "break", "case", "catch", "class", "const", "continue", "debugger",
        "default", "delete", "do", "else", "enum", "export", "extends", "false", "finally",
        "for", "from", "function", "get", "if", "import", "in", "instanceof", "let", "new",
        "null", "of", "return", "set", "static", "super", "switch", "this", "throw", "true",
        "try", "typeof", "undefined", "var", "void", "while", "with", "yield"
    ]

    private static let punctuators: [String] = [
        ">>>=", "===", "!==", ">>>", "**=", "<<=", ">>=", "&&=", "||=", "??=", "...",
        "=>", "==", "!=", "<=", ">=", "&&", "||", "??", "?.", "++", "--",
        "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<", ">>", "**"
    ]

    init(_ input: String) {
        self.chars = Array(input)
    }

    private var n: Int { chars.count }

    private func matchesExact(_ target: String, at idx: Int) -> Bool {
        let arr = Array(target)
        guard idx + arr.count <= n else { return false }
        for k in 0..<arr.count where chars[idx + k] != arr[k] {
            return false
        }
        return true
    }

    private func isIdentStart(_ c: Character) -> Bool {
        c.isLetter || c == "_" || c == "$"
    }

    private func isIdentPart(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "_" || c == "$"
    }

    mutating func tokenize() throws -> [JSToken] {
        var tokens: [JSToken] = []
        var prevSignificant: JSToken?
        var controlParenStack: [Bool] = []
        var lastClosedParenAllowsRegex = false

        while i < n {
            let c = chars[i]

            if c.isWhitespace {
                let start = i
                var hasNewline = false
                while i < n && chars[i].isWhitespace {
                    if chars[i].isNewline { hasNewline = true }
                    i += 1
                }
                tokens.append(JSToken(kind: .whitespace, text: String(chars[start..<i]), hasNewline: hasNewline))
                continue
            }

            if c == "/", i + 1 < n, chars[i + 1] == "/" {
                let start = i
                while i < n && !chars[i].isNewline { i += 1 }
                tokens.append(JSToken(kind: .lineComment, text: String(chars[start..<i])))
                continue
            }

            if c == "/", i + 1 < n, chars[i + 1] == "*" {
                let start = i
                i += 2
                var closed = false
                while i < n {
                    if chars[i] == "*", i + 1 < n, chars[i + 1] == "/" {
                        i += 2
                        closed = true
                        break
                    }
                    i += 1
                }
                guard closed else {
                    throw FormatterError.malformed("块注释未闭合（缺少 */）")
                }
                let text = String(chars[start..<i])
                tokens.append(JSToken(kind: .blockComment, text: text, hasNewline: text.contains("\n")))
                continue
            }

            if c == "'" || c == "\"" {
                let start = i
                let text = try scanString()
                i = start + text.count
                let token = JSToken(kind: .string, text: text)
                tokens.append(token)
                prevSignificant = token
                continue
            }

            if c == "`" {
                let start = i
                try scanTemplate()
                let token = JSToken(kind: .template, text: String(chars[start..<i]))
                tokens.append(token)
                prevSignificant = token
                continue
            }

            if c == "/" {
                let allowed = JSLogic.regexAllowed(after: prevSignificant, closedParenAllowsRegex: lastClosedParenAllowsRegex)
                if allowed, let end = tryScanRegex(from: i) {
                    let token = JSToken(kind: .regex, text: String(chars[i..<end]))
                    i = end
                    tokens.append(token)
                    prevSignificant = token
                    continue
                }
            }

            if c.isNumber || (c == "." && i + 1 < n && chars[i + 1].isNumber) {
                let token = scanNumber()
                tokens.append(token)
                prevSignificant = token
                continue
            }

            if isIdentStart(c) {
                let start = i
                i += 1
                while i < n && isIdentPart(chars[i]) { i += 1 }
                let text = String(chars[start..<i])
                let kind: JSKind = JSTokenizer.keywordSet.contains(text) ? .keyword : .identifier
                let token = JSToken(kind: kind, text: text)
                tokens.append(token)
                prevSignificant = token
                continue
            }

            // 运算符 / 标点
            var matched: String?
            for p in JSTokenizer.punctuators where matchesExact(p, at: i) {
                matched = p
                break
            }
            let text = matched ?? String(c)
            i += text.count
            let token = JSToken(kind: .punctuator, text: text)
            if text == "(" {
                var isControl = false
                if let p = prevSignificant, p.kind == .keyword, ["if", "while", "for", "with"].contains(p.text) {
                    isControl = true
                }
                controlParenStack.append(isControl)
            } else if text == ")" {
                lastClosedParenAllowsRegex = controlParenStack.popLast() ?? false
            }
            tokens.append(token)
            prevSignificant = token
        }
        return tokens
    }

    private mutating func scanString() throws -> String {
        let start = i
        let quote = chars[i]
        var j = i + 1
        while j < n {
            let ch = chars[j]
            if ch == "\\" {
                j += 2
                continue
            }
            if ch == quote {
                j += 1
                return String(chars[start..<j])
            }
            if ch.isNewline {
                throw FormatterError.malformed("字符串未闭合")
            }
            j += 1
        }
        throw FormatterError.malformed("字符串未闭合")
    }

    /// 从反引号开始扫描整个模板字符串，内部 `${...}` 按 JS 表达式跳过。
    private mutating func scanTemplate() throws {
        i += 1
        while i < n {
            let c = chars[i]
            if c == "\\" {
                i += 2
                continue
            }
            if c == "`" {
                i += 1
                return
            }
            if c == "$", i + 1 < n, chars[i + 1] == "{" {
                i += 2
                try scanTemplateInterpolation()
                continue
            }
            i += 1
        }
        throw FormatterError.malformed("模板字符串未闭合")
    }

    private mutating func scanTemplateInterpolation() throws {
        var depth = 1
        while i < n {
            let c = chars[i]
            if c == "{" {
                depth += 1
                i += 1
            } else if c == "}" {
                depth -= 1
                i += 1
                if depth == 0 { return }
            } else if c == "'" || c == "\"" {
                let start = i
                let text = try scanString()
                i = start + text.count
            } else if c == "`" {
                try scanTemplate()
            } else if c == "/", i + 1 < n, chars[i + 1] == "/" {
                while i < n, !chars[i].isNewline { i += 1 }
            } else if c == "/", i + 1 < n, chars[i + 1] == "*" {
                i += 2
                var closed = false
                while i < n {
                    if chars[i] == "*", i + 1 < n, chars[i + 1] == "/" {
                        i += 2
                        closed = true
                        break
                    }
                    i += 1
                }
                if !closed {
                    throw FormatterError.malformed("块注释未闭合（缺少 */）")
                }
            } else {
                i += 1
            }
        }
        throw FormatterError.malformed("模板字符串插值未闭合")
    }

    /// 尝试把 `/` 起头的内容扫成正则字面量；失败返回 nil（按除号处理）。
    private func tryScanRegex(from start: Int) -> Int? {
        var j = start + 1
        guard j < n else { return nil }
        var inClass = false
        while j < n {
            let c = chars[j]
            if c == "\\" {
                j += 2
                continue
            }
            if c.isNewline { return nil }
            if inClass {
                if c == "]" { inClass = false }
                j += 1
                continue
            }
            if c == "[" {
                inClass = true
                j += 1
                continue
            }
            if c == "/" {
                j += 1
                while j < n, isIdentPart(chars[j]) { j += 1 }
                return j
            }
            j += 1
        }
        return nil
    }

    private mutating func scanNumber() -> JSToken {
        let start = i
        if chars[i] == "0", i + 1 < n, "xXbBoO".contains(chars[i + 1]) {
            i += 2
            while i < n, chars[i].isHexDigit || chars[i] == "_" { i += 1 }
            if i < n, chars[i] == "n" { i += 1 }
        } else {
            while i < n {
                let ch = chars[i]
                if ch.isNumber || ch == "_" || ch == "." {
                    i += 1
                    continue
                }
                if ch == "e" || ch == "E" {
                    i += 1
                    if i < n, chars[i] == "+" || chars[i] == "-" { i += 1 }
                    continue
                }
                if ch == "n" {
                    i += 1
                    break
                }
                break
            }
        }
        return JSToken(kind: .number, text: String(chars[start..<i]))
    }
}

/// JavaScript 美化 / 压缩逻辑。
/// 美化：按块缩进换行，字符串、模板字符串、正则字面量与注释原样保留。
/// 压缩：保守去掉注释与多余空白，保留 ASI 所需的换行。
enum JSLogic {

    static let binaryOperators: Set<String> = [
        "=", "==", "===", "!=", "!==", "<", ">", "<=", ">=", "+", "-", "*", "/", "%", "**",
        "&&", "||", "??", "+=", "-=", "*=", "/=", "%=", "**=", "&=", "|=", "^=",
        "<<=", ">>=", ">>>=", "<<", ">>", ">>>", "&", "|", "^"
    ]

    static let regexAllowingKeywords: Set<String> = [
        "return", "typeof", "instanceof", "in", "of", "new", "delete", "void", "throw",
        "case", "do", "else", "yield", "await", "default"
    ]

    static func regexAllowed(after prev: JSToken?, closedParenAllowsRegex: Bool) -> Bool {
        guard let p = prev else { return true }
        switch p.kind {
        case .identifier, .number, .string, .template, .regex:
            return false
        case .keyword:
            return regexAllowingKeywords.contains(p.text)
        case .punctuator:
            if p.text == ")" { return closedParenAllowsRegex }
            if p.text == "]" { return false }
            if p.text == "}" { return true }
            if p.text == "++" || p.text == "--" { return false }
            return true
        default:
            return true
        }
    }

    static func isBinaryOperator(_ text: String) -> Bool {
        binaryOperators.contains(text)
    }

    // MARK: - Beautify

    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try FormatterText.requireNonEmpty(input)
        var tokenizer = JSTokenizer(input)
        let all = try tokenizer.tokenize()
        let toks = all.filter { $0.kind != .whitespace }
        try validateBalanced(toks)
        let unit = options.indent.unit

        var out = ""
        var atLineStart = true
        var indent = 0
        var prev: JSToken?
        var ternaryPending = 0
        var inCaseLabel = false
        var parenStack: [Bool] = []
        var braceStack: [Bool] = []

        func trimTrailingSpaces() {
            while out.last == " " { out.removeLast() }
        }
        func ensureSpace() {
            guard !atLineStart, let last = out.last else { return }
            if last != " " && last != "\n" { out.append(" ") }
        }
        func write(_ s: String) {
            if atLineStart {
                out += String(repeating: unit, count: indent)
                atLineStart = false
            }
            out += s
        }
        func newline() {
            trimTrailingSpaces()
            if !out.isEmpty && !out.hasSuffix("\n") { out.append("\n") }
            atLineStart = true
        }
        func nextCodeIndex(after idx: Int) -> Int? {
            var j = idx + 1
            while j < toks.count {
                if toks[j].kind != .lineComment && toks[j].kind != .blockComment {
                    return j
                }
                j += 1
            }
            return nil
        }
        func prevIsAtomLike(_ t: JSToken?) -> Bool {
            guard let t = t else { return false }
            switch t.kind {
            case .identifier, .keyword, .number, .string, .template, .regex:
                return true
            case .punctuator:
                return [")", "]"].contains(t.text)
            default:
                return false
            }
        }
        func spaceBeforeAtom() {
            guard !atLineStart, let p = prev else { return }
            switch p.kind {
            case .identifier, .keyword, .number, .string, .template, .regex:
                ensureSpace()
            case .punctuator:
                if [")", "]"].contains(p.text) { ensureSpace() }
            default:
                break
            }
        }
        func handleBinaryOperator(_ op: String) {
            if op == "+" || op == "-" {
                let unary: Bool
                if let pv = prev {
                    switch pv.kind {
                    case .punctuator:
                        unary = ![")", "]", "}"].contains(pv.text)
                    case .keyword:
                        unary = ["return", "throw", "case", "typeof", "void", "delete", "new", "await", "yield", "in", "of", "instanceof"].contains(pv.text)
                    default:
                        unary = false
                    }
                } else {
                    unary = true
                }
                if unary {
                    if let pv = prev, pv.kind == .keyword { ensureSpace() }
                    write(op)
                    return
                }
                ensureSpace()
                write(op)
                ensureSpace()
                return
            }
            if op == "*" {
                if let pv = prev, pv.kind == .keyword, ["function", "yield"].contains(pv.text) {
                    trimTrailingSpaces()
                    write("*")
                    ensureSpace()
                    return
                }
                if atLineStart || prev == nil || (prev!.kind == .punctuator && ["{", ",", ";"].contains(prev!.text)) {
                    write("*")
                    return
                }
                ensureSpace()
                write("*")
                ensureSpace()
                return
            }
            ensureSpace()
            write(op)
            ensureSpace()
        }

        var idx = 0
        while idx < toks.count {
            let t = toks[idx]
            switch t.kind {
            case .lineComment:
                if atLineStart {
                    write(t.text)
                } else {
                    ensureSpace()
                    write(t.text)
                }
                newline()

            case .blockComment:
                if atLineStart {
                    write(t.text)
                } else if prevIsAtomLike(prev) {
                    ensureSpace()
                    write(t.text)
                } else {
                    write(t.text)
                }
                if t.text.contains("\n") {
                    newline()
                } else if let ni = nextCodeIndex(after: idx),
                          !(toks[ni].kind == .punctuator && [")", "]", ";", ",", "."].contains(toks[ni].text)) {
                    ensureSpace()
                }

            case .string, .template, .regex, .number, .identifier:
                spaceBeforeAtom()
                write(t.text)

            case .keyword:
                let kw = t.text
                switch kw {
                case "else", "catch", "finally":
                    if atLineStart {
                        write(kw)
                    } else {
                        ensureSpace()
                        write(kw)
                    }
                case "while":
                    spaceBeforeAtom()
                    write(kw)
                case "case", "default":
                    if !atLineStart { newline() }
                    write(kw)
                    inCaseLabel = true
                case "in", "instanceof":
                    ensureSpace()
                    write(kw)
                    ensureSpace()
                default:
                    spaceBeforeAtom()
                    write(kw)
                }

            case .punctuator:
                let p = t.text
                switch p {
                case "{":
                    var noSpace = false
                    if atLineStart {
                        noSpace = true
                    } else if let pv = prev, pv.kind == .punctuator, ["(", "[", ".", "?."].contains(pv.text) {
                        noSpace = true
                    }
                    if !noSpace { ensureSpace() }
                    write("{")
                    if let ni = nextCodeIndex(after: idx), toks[ni].kind == .punctuator, toks[ni].text == "}" {
                        braceStack.append(false)
                    } else {
                        braceStack.append(true)
                        newline()
                        indent += 1
                    }

                case "}":
                    let didIndent = braceStack.popLast() ?? true
                    if didIndent {
                        indent = max(0, indent - 1)
                        if out.hasSuffix("{") {
                            write("}")
                        } else {
                            newline()
                            write("}")
                        }
                    } else {
                        write("}")
                    }
                    if let ni = nextCodeIndex(after: idx) {
                        let nt = toks[ni]
                        if nt.kind == .keyword, ["else", "catch", "finally", "while"].contains(nt.text) {
                            ensureSpace()
                        } else if nt.kind == .punctuator {
                            if [";", ",", ")", "]", ".", "?.", ":", "?"].contains(nt.text) {
                                // 紧贴不换行
                            } else if JSLogic.isBinaryOperator(nt.text) {
                                ensureSpace()
                            } else {
                                newline()
                            }
                        } else {
                            newline()
                        }
                    }

                case "(":
                    var addSpace = false
                    if let pv = prev {
                        if pv.kind == .keyword, ["if", "for", "while", "switch", "catch", "with", "return", "throw", "typeof", "void", "delete", "new", "await", "yield", "in", "of", "instanceof", "case", "function", "else", "do"].contains(pv.text) {
                            addSpace = true
                        } else if pv.kind == .punctuator, [")", "]"].contains(pv.text) {
                            addSpace = true
                        }
                    }
                    if addSpace { ensureSpace() }
                    write("(")
                    let isFor = prev?.kind == .keyword && prev?.text == "for"
                    parenStack.append(isFor)

                case ")":
                    trimTrailingSpaces()
                    write(")")
                    _ = parenStack.popLast()

                case "[":
                    if let pv = prev, pv.kind == .keyword,
                       ["return", "in", "of", "typeof", "instanceof", "new", "delete", "void", "throw", "case", "yield", "await", "else", "do"].contains(pv.text) {
                        ensureSpace()
                    }
                    write("[")

                case "]":
                    trimTrailingSpaces()
                    write("]")

                case ";":
                    trimTrailingSpaces()
                    write(";")
                    if parenStack.last == true {
                        ensureSpace()
                    } else {
                        newline()
                        inCaseLabel = false
                    }

                case ",":
                    trimTrailingSpaces()
                    write(",")
                    ensureSpace()

                case ":":
                    trimTrailingSpaces()
                    if ternaryPending > 0 {
                        ternaryPending -= 1
                        ensureSpace()
                        write(":")
                        ensureSpace()
                    } else if inCaseLabel {
                        write(":")
                        newline()
                        inCaseLabel = false
                    } else {
                        write(":")
                        ensureSpace()
                    }

                case "?":
                    ternaryPending += 1
                    ensureSpace()
                    write("?")
                    ensureSpace()

                case ".", "?.":
                    trimTrailingSpaces()
                    write(p)

                case "...":
                    if prevIsAtomLike(prev) { ensureSpace() }
                    write(p)

                case "++", "--":
                    trimTrailingSpaces()
                    write(p)

                case "!", "~":
                    if prevIsAtomLike(prev) { ensureSpace() }
                    write(p)

                case "=>":
                    ensureSpace()
                    write("=>")
                    ensureSpace()

                default:
                    if JSLogic.isBinaryOperator(p) {
                        handleBinaryOperator(p)
                    } else {
                        write(p)
                    }
                }

            default:
                write(t.text)
            }

            if t.kind != .lineComment && t.kind != .blockComment {
                prev = t
            }
            idx += 1
        }

        while let last = out.last, last == " " || last == "\n" {
            out.removeLast()
        }
        return out
    }

    // MARK: - Minify

    static func minify(_ input: String) throws -> String {
        try FormatterText.requireNonEmpty(input)
        var tokenizer = JSTokenizer(input)
        let tokens = try tokenizer.tokenize()
        try validateBalanced(tokens.filter { $0.kind != .whitespace })

        var out = ""
        var prev: JSToken?
        var pendingNewline = false

        for t in tokens {
            switch t.kind {
            case .whitespace:
                if t.hasNewline { pendingNewline = true }
            case .lineComment:
                continue
            case .blockComment:
                if t.hasNewline { pendingNewline = true }
            default:
                if let p = prev {
                    if pendingNewline && needsNewlineAfter(p, before: t) {
                        out += "\n"
                    } else if needsSpaceBetween(p, t) {
                        out += " "
                    }
                }
                out += t.text
                prev = t
                pendingNewline = false
            }
        }
        return out
    }

    /// 校验 `()`、`[]`、`{}` 配对，不平衡时抛出格式错误。
    static func validateBalanced(_ tokens: [JSToken]) throws {
        var stack: [String] = []
        for t in tokens where t.kind == .punctuator {
            switch t.text {
            case "(":
                stack.append(")")
            case "[":
                stack.append("]")
            case "{":
                stack.append("}")
            case ")", "]", "}":
                guard let top = stack.popLast() else {
                    throw FormatterError.malformed("多余的 \(t.text)")
                }
                if top != t.text {
                    throw FormatterError.malformed("括号不匹配：期望 \(top)，实际 \(t.text)")
                }
            default:
                break
            }
        }
        if let top = stack.last {
            throw FormatterError.malformed("括号未闭合：缺少 \(top)")
        }
    }

    private static func isIdentChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "_" || c == "$"
    }

    static func needsSpaceBetween(_ p: JSToken, _ n: JSToken) -> Bool {
        guard let pc = p.text.last, let nc = n.text.first else { return false }
        if isIdentChar(pc) && isIdentChar(nc) { return true }
        if (pc == "+" && nc == "+") || (pc == "-" && nc == "-") { return true }
        if pc == "/" && (nc == "/" || nc == "*") { return true }
        if p.kind == .regex && isIdentChar(nc) { return true }
        if p.kind == .number && nc == "." { return true }
        if pc == "<" && nc == "!" { return true }
        return false
    }

    static func canEndExpression(_ t: JSToken) -> Bool {
        switch t.kind {
        case .identifier, .number, .string, .template, .regex:
            return true
        case .keyword:
            return ["this", "true", "false", "null", "super", "undefined"].contains(t.text)
        case .punctuator:
            return [")", "]", "}", "++", "--"].contains(t.text)
        default:
            return false
        }
    }

    static func canStartExpression(_ t: JSToken) -> Bool {
        switch t.kind {
        case .identifier, .number, .string, .template, .regex:
            return true
        case .keyword:
            return !["in", "instanceof", "else", "catch", "finally"].contains(t.text)
        case .punctuator:
            return ["{", "!", "~", "++", "--"].contains(t.text)
        default:
            return false
        }
    }

    static func needsNewlineAfter(_ p: JSToken, before n: JSToken) -> Bool {
        if p.kind == .keyword, ["return", "throw", "break", "continue", "yield"].contains(p.text) {
            return true
        }
        return canEndExpression(p) && canStartExpression(n)
    }
}
