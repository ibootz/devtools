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
    let bytes: [UInt8]
    let lineComments: Bool
    private var i = 0
    /// 每层圆括号是否属于 `url()` 一类函数，其中的 `//` 是地址而不是注释。
    private var parens: [Bool] = []
    private var tokens: [StyleToken] = []
    private var spaceBefore = false

    init(_ input: String, lineComments: Bool) {
        bytes = FormatterText.bytes(input)
        self.lineComments = lineComments
    }

    private var n: Int { bytes.count }

    private func byte(at index: Int) -> UInt8 { index < n ? bytes[index] : 0 }

    private static func isPunctuator(_ c: UInt8) -> Bool {
        switch c {
        case UInt8(ascii: "{"), UInt8(ascii: "}"), UInt8(ascii: ";"), UInt8(ascii: ":"), UInt8(ascii: ","),
             UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: "["), UInt8(ascii: "]"), UInt8(ascii: ">"),
             UInt8(ascii: "+"), UInt8(ascii: "~"), UInt8(ascii: "="), UInt8(ascii: "!"):
            return true
        default:
            return false
        }
    }

    private static func isNewline(_ c: UInt8) -> Bool { c.isLineBreak || c == 0x0C }

    private func isQuote(at index: Int) -> Bool {
        byte(at: index) == UInt8(ascii: "\"") || byte(at: index) == UInt8(ascii: "'")
    }

    private func isInterpolation(at index: Int) -> Bool {
        byte(at: index + 1) == UInt8(ascii: "{") && (bytes[index] == UInt8(ascii: "#") || bytes[index] == UInt8(ascii: "@"))
    }

    private func isBlockComment(at index: Int) -> Bool {
        byte(at: index) == UInt8(ascii: "/") && byte(at: index + 1) == UInt8(ascii: "*")
    }

    private func isLineComment(at index: Int) -> Bool {
        guard lineComments, byte(at: index) == UInt8(ascii: "/"), byte(at: index + 1) == UInt8(ascii: "/") else { return false }
        if parens.last == true { return false }
        // 未加引号的 `http://…`
        guard index > 0, bytes[index - 1] == UInt8(ascii: ":") else { return true }
        let before = bytes[..<(index - 1)]
        return !["http", "https", "ftp", "file"].contains { before.suffix($0.utf8.count).elementsEqual($0.utf8) }
    }

    private func text(from start: Int) -> String {
        String(decoding: bytes[start..<i], as: UTF8.self)
    }

    private mutating func append(_ kind: StyleToken.Kind) {
        tokens.append(StyleToken(kind: kind, spaceBefore: spaceBefore))
        spaceBefore = false
    }

    mutating func tokenize() throws -> [StyleToken] {
        tokens.reserveCapacity(n / 4)
        while i < n {
            let c = bytes[i]
            let start = i
            if c.isMarkupSpace {
                spaceBefore = true
                i += 1
            } else if isBlockComment(at: i) {
                try skipBlockComment()
                append(.comment(text(from: start), isLine: false))
            } else if isLineComment(at: i) {
                i = bytes[i...].firstIndex(where: StyleLexer.isNewline) ?? n
                append(.comment(text(from: start), isLine: true))
            } else if let length = htmlCommentMarkLength {
                i += length
                append(.comment(text(from: start), isLine: false))
            } else if isQuote(at: i) {
                try skipString()
                append(.string(text(from: start)))
            } else if StyleLexer.isPunctuator(c) {
                if c == UInt8(ascii: "(") { parens.append(isURLFunction) }
                if c == UInt8(ascii: ")") { _ = parens.popLast() }
                i += 1
                append(.punct(Character(UnicodeScalar(c))))
            } else {
                try scanWord()
            }
        }
        return tokens
    }

    /// 旧式样式表首尾的 `<!--` 与 `-->`，在 CSS 语法里等同空白。
    private var htmlCommentMarkLength: Int? {
        guard parens.isEmpty else { return nil }
        if bytes[i...].starts(with: "<!--".utf8) { return 4 }
        if bytes[i...].starts(with: "-->".utf8), isStatementStart { return 3 }
        return nil
    }

    private var isStatementStart: Bool {
        guard parens.isEmpty, let last = tokens.last else { return parens.isEmpty }
        switch last.kind {
        case .punct(let c): return c == "{" || c == "}" || c == ";"
        case .comment: return true
        case .word, .string: return false
        }
    }

    /// 刚读到的 `(` 是否紧跟在以 `url` 结尾的函数名之后。
    private var isURLFunction: Bool {
        guard !spaceBefore, case .word(let name)? = tokens.last?.kind else { return false }
        return name.lowercased().hasSuffix("url")
    }

    // MARK: - 单词

    private mutating func scanWord() throws {
        let start = i
        let startsStatement = isStatementStart
        while i < n {
            let c = bytes[i]
            if c.isMarkupSpace || isQuote(at: i) || StyleLexer.isPunctuator(c) || isBlockComment(at: i) || isLineComment(at: i) {
                break
            }
            if isInterpolation(at: i) {
                try skipInterpolation()
            } else {
                // 转义字符属于名称本身，如 `.sm\:flex`。
                i += c == UInt8(ascii: "\\") && i + 1 < n && !StyleLexer.isNewline(bytes[i + 1]) ? 2 : 1
            }
        }
        i = min(i, n)
        if i - start == 3, byte(at: i) == UInt8(ascii: "("), text(from: start).lowercased() == "url" {
            try skipParens()
        }
        append(.word(text(from: start)))
        if startsStatement, bytes[start...].starts(with: "--".utf8) { try scanCustomPropertyValue() }
    }

    /// 自定义属性的值可以含花括号，如 `--x: { a: b }`。这种值整体原样保留，不当作嵌套块。
    private mutating func scanCustomPropertyValue() throws {
        var colon = i
        while byte(at: colon).isMarkupSpace { colon += 1 }
        guard byte(at: colon) == UInt8(ascii: ":") else { return }
        let resume = i
        i = colon + 1
        var depth = 0
        var isRaw = false
        scan: while i < n {
            if isBlockComment(at: i) {
                try skipBlockComment()
            } else if isQuote(at: i) {
                try skipString()
            } else {
                switch bytes[i] {
                case UInt8(ascii: "\\"):
                    i += 1
                case UInt8(ascii: "{"):
                    isRaw = true
                    depth += 1
                case UInt8(ascii: "("), UInt8(ascii: "["):
                    depth += 1
                case UInt8(ascii: "}") where depth == 0, UInt8(ascii: ";") where depth == 0:
                    break scan
                case UInt8(ascii: "}"), UInt8(ascii: ")"), UInt8(ascii: "]"):
                    depth -= 1
                case UInt8(ascii: "/") where lineComments && byte(at: i + 1) == UInt8(ascii: "/"):
                    isRaw = true
                default:
                    break
                }
                i += 1
            }
        }
        let end = min(i, n)
        guard isRaw else {
            i = resume
            return
        }
        append(.punct(":"))
        i = end
        let value = FormatterText.trimmed(bytes[(colon + 1)..<end])
        if !value.isEmpty { append(.word(String(decoding: value, as: UTF8.self))) }
    }

    // MARK: - 成对结构

    private mutating func skipBlockComment() throws {
        guard let end = FormatterText.find("*/", in: bytes, from: i + 2) else {
            throw FormatterError.malformed("块注释未闭合（缺少 */）")
        }
        i = end + 2
    }

    private mutating func skipString() throws {
        let quote = bytes[i]
        i += 1
        while i < n {
            let c = bytes[i]
            i += 1
            if c == quote { return }
            if StyleLexer.isNewline(c) { break }
            if c == UInt8(ascii: "\\") {
                // 反斜杠接换行表示续行，`\r\n` 算一个换行
                i += byte(at: i) == 0x0D && byte(at: i + 1) == 0x0A ? 2 : 1
            }
        }
        throw FormatterError.malformed("字符串未闭合")
    }

    /// 从 `#` 或 `@` 开始，跳过 `#{...}` / `@{...}` 插值（支持嵌套与引号）。
    private mutating func skipInterpolation() throws {
        i += 1
        try skipBalanced(UInt8(ascii: "{"), UInt8(ascii: "}"), error: "插值表达式未闭合")
    }

    /// 从 `(` 跳到配对的 `)` 之后。
    private mutating func skipParens() throws {
        try skipBalanced(UInt8(ascii: "("), UInt8(ascii: ")"), error: "圆括号未闭合")
    }

    private mutating func skipBalanced(_ open: UInt8, _ close: UInt8, error: String) throws {
        var depth = 0
        while i < n {
            let c = bytes[i]
            if isQuote(at: i) {
                let start = i
                do { try skipString() } catch {
                    // 地址里单独出现的引号，如 `url(it's.png)`
                    i = start + 1
                }
                continue
            }
            i += 1
            if c == UInt8(ascii: "\\") {
                i += 1
            } else if c == open {
                depth += 1
            } else if c == close {
                depth -= 1
                if depth == 0 { return }
            }
        }
        throw FormatterError.malformed(error)
    }
}

/// 样式表美化 / 压缩引擎（CSS / LESS / SCSS 共用，差异仅在 `//` 行注释开关）。
///
/// 两种输出共用同一套分句与空白规则：有含义的空白（后代选择器、calc 运算符等）跟随源码，
/// 只有不影响含义的位置才由输出风格增删。
enum CSSStyleEngine {

    static func beautify(_ input: String, options: FormatterOptions, lineComments: Bool) throws -> String {
        var out = FormatterOutput(unit: options.indent.unit, capacity: input.utf8.count * 3 / 2)
        try forEachStatement(input, lineComments: lineComments) { statement, depth in
            out.newline()
            out.indent = depth
            switch statement {
            case .comment(let raw):
                out.write(text: raw)
            case .open(let prelude):
                let text = StyleStatementPrinter.print(prelude, isPrelude: true, compact: false)
                out.write(text: text.isEmpty ? "{" : text + " {")
            case .declaration(let tokens):
                out.write(text: StyleStatementPrinter.print(tokens, isPrelude: false, compact: false) + ";")
            case .close(let hasSemicolon):
                out.write(text: hasSemicolon ? "};" : "}")
            }
        }
        return out.finish()
    }

    static func minify(_ input: String, lineComments: Bool) throws -> String {
        var out = ""
        try forEachStatement(input, lineComments: lineComments) { statement, _ in
            switch statement {
            case .comment(let raw):
                // `/*! … */` 是要求保留的许可声明
                if raw.hasPrefix("/*!") { out += raw }
            case .open(let prelude):
                out += StyleStatementPrinter.print(prelude, isPrelude: true, compact: true) + "{"
            case .declaration(let tokens):
                let text = StyleStatementPrinter.print(tokens, isPrelude: false, compact: true)
                if !text.isEmpty { out += text + ";" }
            case .close(let hasSemicolon):
                if out.utf8.last == UInt8(ascii: ";") { out.removeLast() }
                out += hasSemicolon ? "};" : "}"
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
        /// LESS 的规则集变量 `@r: { … };` 以分号收尾，其余块没有。
        case close(hasSemicolon: Bool)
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
        /// 尚未闭合的各层块是否为规则集变量。
        var isRulesetVariable: [Bool] = []

        func flushDeclaration() {
            if !buffer.isEmpty { body(.declaration(buffer), depth) }
            buffer.removeAll()
        }

        let tokens = try lexer.tokenize()
        for (index, token) in tokens.enumerated() {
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
                    isRulesetVariable.append(buffer.first?.word?.hasPrefix("@") == true && buffer.last?.isPunct(":") == true)
                    buffer.removeAll()
                    depth += 1
                case "}":
                    flushDeclaration()
                    guard depth > 0 else { throw FormatterError.malformed("多余的 }") }
                    depth -= 1
                    let hasSemicolon = isRulesetVariable.removeLast() && index + 1 < tokens.count && tokens[index + 1].isPunct(";")
                    body(.close(hasSemicolon: hasSemicolon), depth)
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
