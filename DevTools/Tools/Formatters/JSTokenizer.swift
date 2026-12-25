import Foundation

enum JSKind: Equatable {
    case hashbang
    case lineComment
    /// `-->` 起头的 HTML 式注释，只有位于行首才是注释。
    case htmlCloseComment
    case blockComment
    case string
    case template
    case regex
    case number
    case identifier
    case keyword(JSKeyword)
    case punctuator(JSPunctuator)
}

enum JSKeyword: String, CaseIterable {
    case async, await, `break`, `case`, `catch`, `class`, const, `continue`, debugger,
         `default`, delete, `do`, `else`, `enum`, export, extends, `false`, finally,
         `for`, from, function, get, `if`, `import`, `in`, instanceof, `let`, new,
         null, of, `return`, set, `static`, `super`, `switch`, this, `throw`, `true`,
         `try`, typeof, undefined, `var`, void, `while`, with, yield

    /// 每个字母占 5 位，关键字最长 10 个字母，不会溢出。
    static func code<S: Sequence>(_ letters: S) -> UInt64 where S.Element == UInt8 {
        letters.reduce(0) { $0 << 5 | UInt64($1 & 0x1F) }
    }

    private static let table = Dictionary(uniqueKeysWithValues: allCases.map { (code($0.rawValue.utf8), $0) })

    init?(_ word: ArraySlice<UInt8>) {
        guard (2...10).contains(word.count), word.allSatisfy({ $0 >= 0x61 && $0 <= 0x7A }),
              let keyword = JSKeyword.table[JSKeyword.code(word)] else { return nil }
        self = keyword
    }

    /// 可作变量名或取值，因而能结束一个表达式。
    var canEndExpression: Bool {
        switch self {
        case .this, .true, .false, .null, .super, .undefined,
             .async, .await, .from, .get, .let, .of, .set, .static, .yield:
            return true
        default:
            return false
        }
    }

    /// 后面紧跟的是表达式的开头：此处 `/` 是正则，`+` `-` 是一元运算符。
    var precedesExpression: Bool {
        switch self {
        case .return, .typeof, .instanceof, .in, .new, .delete, .void, .throw,
             .case, .do, .else, .yield, .await, .default, .extends:
            return true
        default:
            return false
        }
    }
}

enum JSPunctuator: Equatable {
    case openBrace, closeBrace, openParen, closeParen, openBracket, closeBracket
    case semicolon, comma, colon, question
    /// `.` 与 `?.`
    case dot
    case ellipsis, arrow
    /// `++` 与 `--`
    case update
    /// `!` 与 `~`
    case not
    /// `+` 与 `-`
    case sign
    case star
    /// 其余二元与赋值运算符
    case binary
    case other
}

struct JSToken: Equatable {
    var kind: JSKind
    let start: Int
    let end: Int
    /// 与上一个 token（含注释）之间有换行。
    let newlineBefore: Bool
    /// 与上一个非注释 token 之间有换行，换行可以在注释里。自动补分号只看这一项。
    var afterNewline = false
    /// 块注释内部含换行，语法上等同于换行。
    var containsNewline = false
    /// 位于操作数的位置，即 `+` `-` 为一元、`++` `--` 为前缀。
    var startsOperand = false
    /// 仅对 `)` `}`：它结束了一个表达式。`if (…)` 的括号、语句块的花括号为 false。
    var endsExpression = false
    /// 仅对 `:`：与三元运算符的 `?` 配对。
    var closesTernary = false
    /// 直接位于类体内（不在成员的括号或函数体里）。
    var inClassBody = false

    var isComment: Bool {
        switch kind {
        case .hashbang, .lineComment, .htmlCloseComment, .blockComment: return true
        default: return false
        }
    }

    func isPunctuator(_ p: JSPunctuator) -> Bool { kind == .punctuator(p) }
}

/// JavaScript 词法分析器：字符串、模板字符串、正则字面量、注释、数字、标识符/关键字、运算符。
///
/// `/` 是正则还是除号取决于前文，这里用括号语境栈推断，规则取自 acorn 的 `tokencontext.js`。
struct JSTokenizer {

    fileprivate struct Context {
        enum Kind {
            /// 语句块、函数体、类体
            case block
            case object
            /// `if (…)`、`for (…)` 等语句头
            case statementParen
            case expressionParen
            case bracket
            /// 模板字符串的 `${…}`
            case interpolation
            /// `function` / `class` 之后、其主体结束之前
            case functionStatement, functionExpression
        }
        let kind: Kind
        var isClass = false
        var isArrowBody = false
        /// 尚未配对 `:` 的 `?` 个数
        var pendingTernaries = 0
    }

    let bytes: [UInt8]
    private var i = 0
    private var tokens: [JSToken] = []
    /// 栈底固定为程序顶层
    private var contexts = [Context(kind: .block)]
    private var operandExpected = true
    private var previous: JSToken?
    private var beforePrevious: JSToken?
    /// 最外层模板字符串的起点；其内部的 token 只用于推断语境，不输出。
    private var templateStart: Int?
    private var templateNewlines = (before: false, after: false)
    private var templateDepth = 0
    private var newlineBefore = false
    private var afterNewline = false
    private var onlyTriviaOnLine = true
    private var sawModuleSyntax = false

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    private var n: Int { bytes.count }

    private func byte(_ offset: Int) -> UInt8 {
        let index = i + offset
        return index < n ? bytes[index] : 0
    }

    private func starts(with text: StaticString) -> Bool {
        let length = text.utf8CodeUnitCount
        guard i + length <= n else { return false }
        for k in 0..<length where bytes[i + k] != text.utf8Start[k] { return false }
        return true
    }

    mutating func tokenize() throws -> [JSToken] {
        tokens.reserveCapacity(n / 4)
        if starts(with: "#!") { scanLineComment(.hashbang) }

        while i < n {
            if skipWhitespace() { continue }
            let c = bytes[i]
            switch c {
            case UInt8(ascii: "/"):
                if byte(1) == UInt8(ascii: "/") {
                    scanLineComment(.lineComment)
                } else if byte(1) == UInt8(ascii: "*") {
                    try scanBlockComment()
                } else if operandExpected, let end = regexEnd() {
                    append(.regex, end: end)
                } else {
                    scanPunctuator()
                }
            case UInt8(ascii: "<") where !sawModuleSyntax && starts(with: "<!--"):
                scanLineComment(.lineComment)
            case UInt8(ascii: "-") where onlyTriviaOnLine && !sawModuleSyntax && starts(with: "-->"):
                scanLineComment(.htmlCloseComment)
            case UInt8(ascii: "'"), UInt8(ascii: "\""):
                append(.string, end: try stringEnd())
            case UInt8(ascii: "`"):
                if templateDepth == 0 {
                    templateStart = i
                    templateNewlines = (newlineBefore, afterNewline)
                }
                templateDepth += 1
                i += 1
                try scanTemplateText()
            case UInt8(ascii: "}") where contexts.last(where: { !$0.kind.isParen })?.kind == .interpolation:
                while contexts.removeLast().kind != .interpolation {}
                i += 1
                try scanTemplateText()
            default:
                if c.isASCIIDigit || (c == UInt8(ascii: ".") && byte(1).isASCIIDigit) {
                    append(.number, end: numberEnd())
                } else if c.isIdentifierPart || c == UInt8(ascii: "\\")
                            || (c == UInt8(ascii: "#") && (byte(1).isIdentifierPart || byte(1) == UInt8(ascii: "\\"))) {
                    scanWord()
                } else {
                    scanPunctuator()
                }
            }
        }
        if templateDepth > 0 {
            throw FormatterError.malformed("模板字符串插值未闭合")
        }
        return tokens
    }

    // MARK: - 空白与注释

    /// 从 `index` 起的空白字符长度；0 表示不是空白。
    private func whitespaceLength(at index: Int) -> (length: Int, isNewline: Bool) {
        let c = bytes[index]
        if c == 0x20 || (c >= 0x09 && c <= 0x0D) { return (1, c.isLineBreak) }
        guard c >= 0xC2 else { return (0, false) }
        let c1 = index + 1 < n ? bytes[index + 1] : 0
        if c == 0xC2 { return (c1 == 0xA0 ? 2 : 0, false) }
        let c2 = index + 2 < n ? bytes[index + 2] : 0
        switch (c, c1, c2) {
        case (0xE2, 0x80, 0xA8), (0xE2, 0x80, 0xA9):
            return (3, true)
        case (0xE2, 0x80, 0x80...0x8A), (0xE2, 0x80, 0xAF), (0xE2, 0x81, 0x9F),
             (0xE1, 0x9A, 0x80), (0xE3, 0x80, 0x80), (0xEF, 0xBB, 0xBF):
            return (3, false)
        default:
            return (0, false)
        }
    }

    private mutating func skipWhitespace() -> Bool {
        let start = i
        while i < n {
            let (length, isNewline) = whitespaceLength(at: i)
            if length == 0 { break }
            if isNewline {
                newlineBefore = true
                afterNewline = true
                onlyTriviaOnLine = true
            }
            i += length
        }
        return i > start
    }

    private mutating func appendComment(_ kind: JSKind, from start: Int, containsNewline: Bool = false) {
        if templateDepth == 0 {
            tokens.append(JSToken(kind: kind, start: start, end: i, newlineBefore: newlineBefore,
                                  containsNewline: containsNewline))
        }
        newlineBefore = false
        afterNewline = afterNewline || containsNewline
    }

    private mutating func scanLineComment(_ kind: JSKind) {
        let start = i
        while i < n, !bytes[i].isLineBreak,
              !(bytes[i] == 0xE2 && whitespaceLength(at: i).isNewline) { i += 1 }
        appendComment(kind, from: start)
    }

    private mutating func scanBlockComment() throws {
        let start = i
        guard let end = FormatterText.find("*/", in: bytes, from: i + 2) else {
            throw FormatterError.malformed("块注释未闭合（缺少 */）")
        }
        i = end + 2
        var hasNewline = false
        for index in start..<end where bytes[index].isLineBreak
            || (bytes[index] == 0xE2 && whitespaceLength(at: index).isNewline) {
            hasNewline = true
            break
        }
        if hasNewline { onlyTriviaOnLine = true }
        appendComment(.blockComment, from: start, containsNewline: hasNewline)
    }

    // MARK: - 字面量

    private func stringEnd() throws -> Int {
        let quote = bytes[i]
        var j = i + 1
        while j < n {
            let c = bytes[j]
            if c == UInt8(ascii: "\\") {
                j += j + 2 < n && bytes[j + 1] == 0x0D && bytes[j + 2] == 0x0A ? 3 : 2
                continue
            }
            if c == quote { return j + 1 }
            if c.isLineBreak { break }
            j += 1
        }
        throw FormatterError.malformed("字符串未闭合")
    }

    /// 扫描模板字符串的文本部分，直到 `${` 或结束的反引号。
    private mutating func scanTemplateText() throws {
        while i < n {
            switch bytes[i] {
            case UInt8(ascii: "\\"):
                i += 2
            case UInt8(ascii: "`"):
                i += 1
                templateDepth -= 1
                let start = templateDepth == 0 ? templateStart! : i - 1
                if templateDepth == 0 { (newlineBefore, afterNewline) = templateNewlines }
                let end = i
                i = start
                append(.template, end: end)
                return
            case UInt8(ascii: "$") where byte(1) == UInt8(ascii: "{"):
                i += 2
                contexts.append(Context(kind: .interpolation))
                operandExpected = true
                return
            default:
                i += 1
            }
        }
        throw FormatterError.malformed("模板字符串未闭合")
    }

    /// 把 `/` 起头的内容扫成正则字面量；同一行内没有结束的 `/` 时返回 nil，按除号处理。
    private func regexEnd() -> Int? {
        var j = i + 1
        var inClass = false
        while j < n {
            let c = bytes[j]
            if c.isLineBreak { return nil }
            if c == UInt8(ascii: "\\") {
                j += 2
                continue
            }
            if c == UInt8(ascii: "[") {
                inClass = true
            } else if c == UInt8(ascii: "]") {
                inClass = false
            } else if c == UInt8(ascii: "/"), !inClass {
                j += 1
                while j < n, isWordByte(at: j) { j += 1 }
                return j
            }
            j += 1
        }
        return nil
    }

    private func numberEnd() -> Int {
        var j = i
        func skipDigits() {
            while j < n, bytes[j].isASCIIDigit || bytes[j] == UInt8(ascii: "_") { j += 1 }
        }
        let prefix = byte(1) | 0x20
        if bytes[i] == UInt8(ascii: "0"), prefix == UInt8(ascii: "x") || prefix == UInt8(ascii: "b") || prefix == UInt8(ascii: "o") {
            j += 2
            while j < n, bytes[j].isASCIILetter || bytes[j].isASCIIDigit || bytes[j] == UInt8(ascii: "_") { j += 1 }
            return j
        }
        skipDigits()
        if j < n, bytes[j] == UInt8(ascii: "n") { return j + 1 }
        if j < n, bytes[j] == UInt8(ascii: ".") {
            j += 1
            skipDigits()
        }
        if j < n, bytes[j] | 0x20 == UInt8(ascii: "e") {
            var k = j + 1
            if k < n, bytes[k] == UInt8(ascii: "+") || bytes[k] == UInt8(ascii: "-") { k += 1 }
            if k < n, bytes[k].isASCIIDigit {
                j = k
                skipDigits()
            }
        }
        return j
    }

    // MARK: - 单词

    private func isWordByte(at index: Int) -> Bool {
        let c = bytes[index]
        return c < 0x80 ? c.isIdentifierPart : whitespaceLength(at: index).length == 0
    }

    private mutating func scanWord() {
        let start = i
        if bytes[i] == UInt8(ascii: "#") { i += 1 }
        while i < n {
            if bytes[i] == UInt8(ascii: "\\") {
                // 标识符里的 \uXXXX 与 \u{…}
                i += 2
                if i < n, bytes[i] == UInt8(ascii: "{") {
                    while i < n, bytes[i] != UInt8(ascii: "}") { i += 1 }
                    i += 1
                }
            } else if isWordByte(at: i) {
                i += 1
            } else {
                break
            }
        }
        let end = min(i, n)
        i = start
        if let keyword = JSKeyword(bytes[start..<end]), !isMemberName(keyword) {
            append(.keyword(keyword), end: end)
        } else {
            append(.identifier, end: end)
        }
    }

    /// 关键字拼写的成员名：`a.default`、`{ case: 1 }`、类里的 `delete() {}`。
    private func isMemberName(_ keyword: JSKeyword) -> Bool {
        guard let previous else { return false }
        if previous.isPunctuator(.dot) { return true }
        let context = contexts[contexts.count - 1]
        if [.static, .get, .set, .async].contains(keyword) { return false }
        if context.kind == .object {
            return previous.isPunctuator(.openBrace) || previous.isPunctuator(.comma)
        }
        guard context.isClassBody else { return false }
        switch previous.kind {
        case .punctuator(.openBrace), .punctuator(.semicolon), .keyword(.static), .keyword(.get), .keyword(.set):
            return true
        default:
            return false
        }
    }

    // MARK: - 标点

    private mutating func scanPunctuator() {
        let (length, punctuator) = punctuatorHere()
        append(.punctuator(punctuator), end: i + length)
    }

    private func punctuatorHere() -> (Int, JSPunctuator) {
        let c = bytes[i], c1 = byte(1), c2 = byte(2)
        let equals = UInt8(ascii: "=")
        switch c {
        case UInt8(ascii: "{"): return (1, .openBrace)
        case UInt8(ascii: "}"): return (1, .closeBrace)
        case UInt8(ascii: "("): return (1, .openParen)
        case UInt8(ascii: ")"): return (1, .closeParen)
        case UInt8(ascii: "["): return (1, .openBracket)
        case UInt8(ascii: "]"): return (1, .closeBracket)
        case UInt8(ascii: ";"): return (1, .semicolon)
        case UInt8(ascii: ","): return (1, .comma)
        case UInt8(ascii: ":"): return (1, .colon)
        case UInt8(ascii: "~"): return (1, .not)
        case UInt8(ascii: "."):
            return c1 == c && c2 == c ? (3, .ellipsis) : (1, .dot)
        case UInt8(ascii: "?"):
            if c1 == c { return (c2 == equals ? 3 : 2, .binary) }
            // `a?.5:1` 是三元表达式
            if c1 == UInt8(ascii: "."), !c2.isASCIIDigit { return (2, .dot) }
            return (1, .question)
        case UInt8(ascii: "+"), UInt8(ascii: "-"):
            if c1 == c { return (2, .update) }
            return c1 == equals ? (2, .binary) : (1, .sign)
        case UInt8(ascii: "*"):
            if c1 == c { return (c2 == equals ? 3 : 2, .binary) }
            return c1 == equals ? (2, .binary) : (1, .star)
        case UInt8(ascii: "!"):
            guard c1 == equals else { return (1, .not) }
            return (c2 == equals ? 3 : 2, .binary)
        case equals:
            if c1 == UInt8(ascii: ">") { return (2, .arrow) }
            guard c1 == equals else { return (1, .binary) }
            return (c2 == equals ? 3 : 2, .binary)
        case UInt8(ascii: "/"), UInt8(ascii: "%"), UInt8(ascii: "^"):
            return (c1 == equals ? 2 : 1, .binary)
        case UInt8(ascii: "&"), UInt8(ascii: "|"), UInt8(ascii: "<"), UInt8(ascii: ">"):
            var length = 1
            let limit = c == UInt8(ascii: ">") ? 3 : 2
            while length < limit, byte(length) == c { length += 1 }
            if byte(length) == equals { length += 1 }
            return (length, .binary)
        default:
            return (1, .other)
        }
    }

    // MARK: - 语境

    private mutating func append(_ kind: JSKind, end: Int) {
        var token = JSToken(kind: kind, start: i, end: end, newlineBefore: newlineBefore,
                             afterNewline: afterNewline, startsOperand: operandExpected)
        i = end
        newlineBefore = false
        afterNewline = false
        onlyTriviaOnLine = false
        updateContext(&token)
        if templateDepth == 0 { tokens.append(token) }
        beforePrevious = previous
        previous = token
    }

    private mutating func updateContext(_ token: inout JSToken) {
        token.inClassBody = contexts[contexts.count - 1].isClassBody
        switch token.kind {
        case .hashbang, .lineComment, .htmlCloseComment, .blockComment:
            break
        case .string, .template, .regex, .number, .identifier:
            operandExpected = false
        case .keyword(let keyword):
            switch keyword {
            case .function, .class:
                let kind: Context.Kind = startsFunctionExpression(token) ? .functionExpression : .functionStatement
                contexts.append(Context(kind: kind, isClass: keyword == .class))
                operandExpected = false
            case .of:
                operandExpected = !operandExpected
            case .import, .export:
                sawModuleSyntax = sawModuleSyntax || (contexts.count == 1 && !isImportExpression)
                operandExpected = false
            default:
                operandExpected = keyword.precedesExpression
            }
        case .punctuator(let punctuator):
            switch punctuator {
            case .openBrace:
                let isBlock = braceStartsBlock(token)
                let owner = contexts[contexts.count - 1]
                let isClassBody = isBlock && owner.isFunction && owner.isClass
                let isArrowBody = previous?.isPunctuator(.arrow) == true
                contexts.append(Context(kind: isBlock ? .block : .object, isClass: isClassBody, isArrowBody: isArrowBody))
                operandExpected = true
            case .openParen:
                contexts.append(Context(kind: followsStatementHead ? .statementParen : .expressionParen))
                operandExpected = true
            case .openBracket:
                contexts.append(Context(kind: .bracket))
                operandExpected = true
            case .closeParen, .closeBrace, .closeBracket:
                guard contexts.count > 1 else {
                    operandExpected = true
                    break
                }
                let closed = contexts.removeLast()
                switch closed.kind {
                case .statementParen:
                    operandExpected = true
                case .block:
                    if let owner = contexts.last, contexts.count > 1, owner.isFunction {
                        contexts.removeLast()
                        operandExpected = owner.kind == .functionStatement
                        token.endsExpression = !operandExpected
                    } else {
                        operandExpected = true
                        token.endsExpression = closed.isArrowBody
                    }
                default:
                    operandExpected = false
                    token.endsExpression = true
                }
            case .question:
                contexts[contexts.count - 1].pendingTernaries += 1
                operandExpected = true
            case .colon:
                token.closesTernary = contexts[contexts.count - 1].pendingTernaries > 0
                if token.closesTernary { contexts[contexts.count - 1].pendingTernaries -= 1 }
                operandExpected = true
            case .dot, .other:
                operandExpected = false
            case .update:
                // 换行后的 `++` 属于下一条语句，是前缀
                if token.afterNewline { operandExpected = true }
                token.startsOperand = operandExpected
            default:
                operandExpected = true
            }
        }
    }

    /// 刚读到的 `import` 是 `import(…)` 或 `import.meta`，不说明源码是模块。
    private var isImportExpression: Bool {
        var j = i
        while j < n, bytes[j].isMarkupSpace { j += 1 }
        return j < n && (bytes[j] == UInt8(ascii: "(") || bytes[j] == UInt8(ascii: "."))
    }

    /// 刚读到的 `(` 是否属于 `if`、`while`、`for`、`with` 的语句头。
    private var followsStatementHead: Bool {
        guard case .keyword(let keyword)? = previous?.kind else { return false }
        switch keyword {
        case .if, .while, .for, .with: return true
        case .await: return beforePrevious?.kind == .keyword(.for)
        default: return false
        }
    }

    private func startsFunctionExpression(_ token: JSToken) -> Bool {
        var before = previous
        if case .keyword(.async)? = before?.kind, !token.afterNewline { before = beforePrevious }
        switch before?.kind {
        case nil, .string, .template, .regex, .number, .identifier:
            return false
        case .keyword(let keyword):
            return keyword == .of || (keyword.precedesExpression && ![.else, .default, .do].contains(keyword))
        case .punctuator(let punctuator):
            switch punctuator {
            case .closeParen, .closeBrace, .closeBracket, .update, .other:
                return false
            case .semicolon:
                return contexts.last?.kind == .statementParen
            case .openBrace:
                return contexts.last?.kind != .block
            case .colon:
                return before!.closesTernary || contexts.last?.kind == .object
            default:
                return true
            }
        default:
            return false
        }
    }

    private func braceStartsBlock(_ token: JSToken) -> Bool {
        if contexts.last?.isFunction == true { return true }
        guard let previous else { return true }
        switch previous.kind {
        case .keyword(let keyword):
            switch keyword {
            case .else, .do, .try, .finally, .catch: return true
            case .static: return token.inClassBody
            case .return: return token.afterNewline
            default: return false
            }
        case .punctuator(let punctuator):
            switch punctuator {
            case .semicolon, .closeParen, .arrow: return true
            case .closeBrace: return operandExpected
            case .openBrace: return contexts.last?.kind == .block
            case .colon: return !previous.closesTernary && contexts.last?.kind != .object
            default: return false
            }
        default:
            return token.afterNewline
        }
    }
}

fileprivate extension JSTokenizer.Context.Kind {
    var isParen: Bool { self == .statementParen || self == .expressionParen || self == .bracket }
}

fileprivate extension JSTokenizer.Context {
    var isClassBody: Bool { isClass && kind == .block }
    var isFunction: Bool { kind == .functionStatement || kind == .functionExpression }
}
