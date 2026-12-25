import Foundation

/// CSS / LESS / SCSS 共用的样式词法 token。
struct StyleToken: Equatable {
    enum Kind: Equatable {
        case word(String)
        case string(String)
        case punct(Character)
        case comment(String, isLine: Bool)
    }

    let kind: Kind
    /// 源码中此 token 前是否有空白。空白在选择器和 calc 中有含义，不能丢。
    var spaceBefore: Bool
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

    /// 圆括号内要求 `//` 前有空白，以区分 `image-url(//cdn...)` 这类未加引号的地址。
    private func startsLineComment(_ c: Character) -> Bool {
        guard lineComments, c == "/", peek(1) == "/" else { return false }
        guard i > 0 else { return true }
        return parenDepth == 0 ? chars[i - 1] != ":" : chars[i - 1].isWhitespace
    }

    mutating func tokenize() throws -> [StyleToken] {
        var tokens: [StyleToken] = []
        var spaceBefore = false

        func append(_ kind: StyleToken.Kind) {
            tokens.append(StyleToken(kind: kind, spaceBefore: spaceBefore))
            spaceBefore = false
        }

        while i < n {
            let c = chars[i]
            if c.isWhitespace {
                spaceBefore = true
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
                append(.comment(String(chars[start..<i]), isLine: false))
                continue
            }
            if startsLineComment(c) {
                let start = i
                i += 2
                while i < n, !chars[i].isNewline { i += 1 }
                append(.comment(String(chars[start..<i]), isLine: true))
                continue
            }
            if c == "\"" || c == "'" {
                append(.string(try scanString()))
                continue
            }
            if (c == "#" || c == "@"), peek(1) == "{" {
                append(.word(try consumeInterpolation()))
                continue
            }
            if StyleLexer.punctSet.contains(c) {
                if c == "(" { parenDepth += 1 }
                if c == ")" { parenDepth = max(0, parenDepth - 1) }
                append(.punct(c))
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
                if startsLineComment(ch) { break }
                if (ch == "#" || ch == "@"), peek(1) == "{" {
                    word += try consumeInterpolation()
                    continue
                }
                word.append(ch)
                i += 1
                // 转义字符属于名称本身，如 `.sm\\:flex`。
                if ch == "\\", i < n, !chars[i].isNewline {
                    word.append(chars[i])
                    i += 1
                }
            }
            if word.isEmpty {
                word.append(chars[i])
                i += 1
            }
            if word.lowercased() == "url", i < n, chars[i] == "(" {
                word += try consumeBalancedParens()
            }
            append(.word(word))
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
///
/// 两种输出共用同一套分句与空白规则：有含义的空白（后代选择器、calc 运算符等）跟随源码，
/// 只有不影响含义的位置才由输出风格增删。
enum CSSStyleEngine {

    static func beautify(_ input: String, options: FormatterOptions, lineComments: Bool) throws -> String {
        let unit = options.indent.unit
        var lines: [String] = []
        try forEachStatement(input, lineComments: lineComments) { statement, depth in
            let prefix = String(repeating: unit, count: depth)
            switch statement {
            case .comment(let raw):
                lines.append(prefix + raw)
            case .open(let prelude):
                let text = StyleStatementPrinter.print(prelude, isPrelude: true, compact: false)
                lines.append(prefix + (text.isEmpty ? "{" : text + " {"))
            case .declaration(let tokens):
                lines.append(prefix + StyleStatementPrinter.print(tokens, isPrelude: false, compact: false) + ";")
            case .close:
                lines.append(prefix + "}")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func minify(_ input: String, lineComments: Bool) throws -> String {
        var out = ""
        try forEachStatement(input, lineComments: lineComments) { statement, _ in
            switch statement {
            case .comment:
                break
            case .open(let prelude):
                out += StyleStatementPrinter.print(prelude, isPrelude: true, compact: true) + "{"
            case .declaration(let tokens):
                let text = StyleStatementPrinter.print(tokens, isPrelude: false, compact: true)
                if !text.isEmpty { out += text + ";" }
            case .close:
                if out.last == ";" { out.removeLast() }
                out += "}"
            }
        }
        return out
    }

    // MARK: - 分句

    private enum Statement {
        /// 语句之间的独立注释。
        case comment(String)
        /// `{` 与它前面的选择器或 at-rule。
        case open([StyleToken])
        /// 以 `;`、`}` 或输入结尾收尾的声明，不含分号。
        case declaration([StyleToken])
        case close
    }

    /// 逐句回调，`depth` 为该句所在的嵌套层级。圆括号、方括号内的 `{ } ;` 属于语句内容。
    private static func forEachStatement(
        _ input: String, lineComments: Bool, _ body: (Statement, Int) -> Void
    ) throws {
        try FormatterText.requireNonEmpty(input)
        var lexer = StyleLexer(input, lineComments: lineComments)
        var buffer: [StyleToken] = []
        var depth = 0
        var parenDepth = 0
        var bracketDepth = 0

        func flushDeclaration() {
            if !buffer.isEmpty { body(.declaration(buffer), depth) }
            buffer.removeAll()
        }

        for token in try lexer.tokenize() {
            if buffer.isEmpty, case .comment(let raw, _) = token.kind {
                body(.comment(raw), depth)
                continue
            }
            guard case .punct(let c) = token.kind else {
                buffer.append(token)
                continue
            }
            if parenDepth == 0, bracketDepth == 0, "{};".contains(c) {
                switch c {
                case "{":
                    body(.open(buffer), depth)
                    buffer.removeAll()
                    depth += 1
                case "}":
                    flushDeclaration()
                    guard depth > 0 else { throw FormatterError.malformed("多余的 }") }
                    depth -= 1
                    body(.close, depth)
                default:
                    flushDeclaration()
                }
                continue
            }
            switch c {
            case "(": parenDepth += 1
            case ")": parenDepth = max(0, parenDepth - 1)
            case "[": bracketDepth += 1
            case "]": bracketDepth = max(0, bracketDepth - 1)
            default: break
            }
            buffer.append(token)
        }

        if parenDepth != 0 { throw FormatterError.malformed("圆括号未闭合") }
        if bracketDepth != 0 { throw FormatterError.malformed("方括号未闭合") }
        flushDeclaration()
        if depth != 0 { throw FormatterError.malformed("花括号未闭合") }
    }
}

/// 把一条语句的 token 排成一行文本。
private struct StyleStatementPrinter {

    /// 当前位置按哪种语法解释空白。
    private enum Scope {
        /// 选择器：空白是后代组合符，`> + ~` 两侧的空白可增删。
        case selector
        /// 属性选择器 `[...]` 内部：运算符两侧空白无含义。
        case attribute
        /// 取值与条件：运算符两侧空白跟随源码；`isGroup` 表示位于圆括号内，冒号是键值分隔。
        case value(isGroup: Bool)
    }

    private static let logicalKeywords: Set<String> = ["and", "or", "not", "only", "when"]
    /// 与圆括号之间补空格也不改变含义的 at-rule；其余（如 LESS 的 `@rules()`）跟随源码。
    private static let spacedAtRules: Set<String> = [
        "@media", "@supports", "@container", "@if", "@elseif", "@while", "@return"
    ]

    static func print(_ tokens: [StyleToken], isPrelude: Bool, compact: Bool) -> String {
        var printer = StyleStatementPrinter(tokens: tokens, isPrelude: isPrelude, compact: compact)
        return printer.run()
    }

    private let tokens: [StyleToken]
    private let isPrelude: Bool
    private let compact: Bool
    private let isAtRule: Bool
    /// 逻辑关键字只在 at-rule 与 LESS guard 中有特殊含义，普通取值里的 `not(` 不能动。
    private var allowsLogicalKeywords: Bool
    private var scopes: [Scope]
    private var hasNameColon = false

    private init(tokens: [StyleToken], isPrelude: Bool, compact: Bool) {
        self.tokens = compact ? StyleStatementPrinter.droppingComments(tokens) : tokens
        self.isPrelude = isPrelude
        self.compact = compact
        let first = self.tokens.first?.word ?? ""
        isAtRule = first.hasPrefix("@") && !first.hasPrefix("@{")
        allowsLogicalKeywords = isAtRule

        let usesSelectorSyntax: Bool
        if isAtRule {
            usesSelectorSyntax = first.lowercased() == "@extend"
        } else {
            // LESS 的混入调用与 `&:extend()` 虽以分号收尾，写法仍是选择器。
            usesSelectorSyntax = isPrelude || first.hasPrefix(".") || first.hasPrefix("&")
                || (first.hasPrefix("#") && !first.hasPrefix("#{"))
        }
        scopes = [usesSelectorSyntax ? .selector : .value(isGroup: false)]
    }

    private mutating func run() -> String {
        var out = ""
        var previousIsNameColon = false
        for index in tokens.indices {
            let token = tokens[index]
            if token.word?.lowercased() == "when", scopes.count == 1, isPrelude, !isPseudoName(at: index) {
                allowsLogicalKeywords = true
                scopes[0] = .value(isGroup: false)
            }
            let isNameColon = isNameColon(at: index)
            if token.isPunct(")") || token.isPunct("]"), scopes.count > 1 { scopes.removeLast() }

            if index > 0, needsSpace(at: index, isNameColon: isNameColon, afterNameColon: previousIsNameColon) {
                out += " "
            }
            out += token.text

            if token.isPunct("(") { scopes.append(parenScope(at: index)) }
            if token.isPunct("[") { scopes.append(bracketScope) }
            if isNameColon, scopes.count == 1 { hasNameColon = true }
            previousIsNameColon = isNameColon
        }
        return out
    }

    // MARK: - 空白规则

    private func needsSpace(at index: Int, isNameColon: Bool, afterNameColon: Bool) -> Bool {
        let token = tokens[index]
        let previous = tokens[index - 1]
        let source = token.spaceBefore

        if previous.isPunct("(") || previous.isPunct("[") || token.isPunct(")") || token.isPunct("]") { return false }
        if token.isPunct(",") || token.isPunct(";") || isNameColon { return false }
        if previous.isPunct(",") || previous.isPunct(";") || afterNameColon { return !compact }

        if case .attribute = scopes[scopes.count - 1] {
            return source && token.isAtom && previous.isAtom
        }
        if token.isComment || previous.isComment {
            // 选择器里的注释不等于空白，补空格会变成后代选择器。
            if case .selector = scopes[scopes.count - 1] { return source }
            return true
        }
        if case .selector = scopes[scopes.count - 1], token.isCombinator || previous.isCombinator {
            let isSign = previous.isPunct("+") && index >= 2 && tokens[index - 2].isPunct("(")
            return !compact && !isSign
        }
        if token.isPunct("!") {
            return index + 1 < tokens.count && tokens[index + 1].isPunct("=") ? source : !compact
        }
        if previous.isPunct("!"), !token.isPunct("=") { return false }
        if token.isPunct("("), requiresSpaceBeforeParen(at: index - 1) { return true }
        if previous.isPunct(")"), allowsLogicalKeywords, isLogicalKeyword(token) { return true }
        return source
    }

    private func requiresSpaceBeforeParen(at index: Int) -> Bool {
        guard let word = tokens[index].word?.lowercased() else { return false }
        if index == 0 { return StyleStatementPrinter.spacedAtRules.contains(word) }
        if word == "if" { return tokens[index - 1].word?.lowercased() == "@else" }
        return allowsLogicalKeywords && isLogicalKeyword(tokens[index]) && !isPseudoName(at: index)
    }

    private func isLogicalKeyword(_ token: StyleToken) -> Bool {
        guard let word = token.word else { return false }
        return StyleStatementPrinter.logicalKeywords.contains(word.lowercased())
    }

    /// 冒号是否为「名称: 值」的分隔符。其余冒号（伪类、`progid:` 等）跟随源码。
    private func isNameColon(at index: Int) -> Bool {
        guard tokens[index].isPunct(":"), case .value(let isGroup) = scopes[scopes.count - 1] else { return false }
        if isGroup { return true }
        if scopes.count > 1 || isPrelude || hasNameColon { return false }
        return !isAtRule || index == 1
    }

    // MARK: - 括号语境

    private func isPseudoName(at index: Int) -> Bool {
        index > 0 && tokens[index - 1].isPunct(":") && !tokens[index].spaceBefore
    }

    private func parenScope(at index: Int) -> Scope {
        guard index > 0, let word = tokens[index - 1].word else { return .value(isGroup: true) }
        if isAtRule, word.lowercased() == "selector" { return .selector }
        if case .selector = scopes[scopes.count - 1], isPseudoName(at: index - 1) { return .selector }
        return .value(isGroup: true)
    }

    private var bracketScope: Scope {
        if case .selector = scopes[scopes.count - 1] { return .attribute }
        return .value(isGroup: false)
    }

    /// 去掉注释，并把注释两侧的空白并给后一个 token；两个名称之间仅隔注释时补空白，避免粘成一个。
    private static func droppingComments(_ tokens: [StyleToken]) -> [StyleToken] {
        var result: [StyleToken] = []
        var skippedComment = false
        var skippedSpace = false
        for var token in tokens {
            if token.isComment {
                skippedComment = true
                skippedSpace = skippedSpace || token.spaceBefore
                continue
            }
            if skippedComment {
                let wouldMerge = result.last?.word != nil
                    && token.word?.first.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } == true
                token.spaceBefore = token.spaceBefore || skippedSpace || wouldMerge
                skippedComment = false
                skippedSpace = false
            }
            result.append(token)
        }
        return result
    }
}

private extension StyleToken {
    var word: String? {
        if case .word(let raw) = kind { return raw }
        return nil
    }

    var isComment: Bool {
        if case .comment = kind { return true }
        return false
    }

    /// 单词或字符串。
    var isAtom: Bool {
        switch kind {
        case .word, .string: return true
        case .punct, .comment: return false
        }
    }

    var isCombinator: Bool { isPunct(">") || isPunct("+") || isPunct("~") }

    func isPunct(_ c: Character) -> Bool { kind == .punct(c) }

    /// 语句内的输出文本。行注释改写成块注释，否则合并成一行后会吞掉后面的代码。
    var text: String {
        switch kind {
        case .word(let raw), .string(let raw):
            return raw
        case .punct(let c):
            return String(c)
        case .comment(let raw, let isLine):
            guard isLine else { return raw }
            let content = raw.dropFirst(2).trimmingCharacters(in: .whitespaces)
            return "/* " + content.replacingOccurrences(of: "*/", with: "* /") + " */"
        }
    }
}
