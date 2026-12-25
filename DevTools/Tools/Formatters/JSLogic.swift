import Foundation

/// JavaScript 美化 / 压缩逻辑。
/// 美化：按块缩进换行，字符串、模板字符串、正则字面量与注释原样保留。
/// 压缩：保守去掉注释与多余空白，`/*! … */` 许可声明除外。
/// 两者都保留自动补分号（ASI）所需的换行。
enum JSLogic {

    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try FormatterText.requireNonEmpty(input)
        var tokenizer = JSTokenizer(FormatterText.bytes(input))
        let tokens = try tokenizer.tokenize()
        try validateBalanced(tokens, in: tokenizer.bytes)
        var printer = JSPrinter(tokens: tokens, bytes: tokenizer.bytes, unit: options.indent.unit)
        return printer.run()
    }

    static func minify(_ input: String) throws -> String {
        try FormatterText.requireNonEmpty(input)
        var tokenizer = JSTokenizer(FormatterText.bytes(input))
        let tokens = try tokenizer.tokenize()
        let bytes = tokenizer.bytes
        try validateBalanced(tokens, in: bytes)

        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var previous: JSToken?
        for token in tokens {
            if token.kind == .hashbang {
                out += bytes[token.start..<token.end]
                out.append(0x0A)
                continue
            }
            if token.isComment {
                guard bytes[token.start..<token.end].starts(with: "/*!".utf8) else { continue }
                // 紧跟在除号后面会变成 `//` 注释
                if out.last == UInt8(ascii: "/") { out.append(0x20) }
                out += bytes[token.start..<token.end]
                if previous == nil { out.append(0x0A) }
                continue
            }
            if let previous {
                if token.afterNewline, JSSpacing.needsNewline(after: previous, before: token) {
                    out.append(0x0A)
                } else if JSSpacing.needsSpace(between: previous, and: token, in: bytes) {
                    out.append(0x20)
                }
            }
            out += bytes[token.start..<token.end]
            previous = token
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// 校验 `()`、`[]`、`{}` 配对，不平衡时抛出格式错误。
    private static func validateBalanced(_ tokens: [JSToken], in bytes: [UInt8]) throws {
        var stack: [UInt8] = []
        for token in tokens {
            guard case .punctuator(let punctuator) = token.kind else { continue }
            switch punctuator {
            case .openParen: stack.append(UInt8(ascii: ")"))
            case .openBracket: stack.append(UInt8(ascii: "]"))
            case .openBrace: stack.append(UInt8(ascii: "}"))
            case .closeParen, .closeBracket, .closeBrace:
                let actual = bytes[token.start]
                guard let expected = stack.popLast() else {
                    throw FormatterError.malformed("多余的 \(Character(UnicodeScalar(actual)))")
                }
                if expected != actual {
                    throw FormatterError.malformed(
                        "括号不匹配：期望 \(Character(UnicodeScalar(expected)))，实际 \(Character(UnicodeScalar(actual)))")
                }
            default:
                break
            }
        }
        if let expected = stack.last {
            throw FormatterError.malformed("括号未闭合：缺少 \(Character(UnicodeScalar(expected)))")
        }
    }
}

/// 两个相邻 token 之间必须有的空白，去掉就会改变含义。
private enum JSSpacing {

    /// 不加空格就会被读成另一个 token。
    static func needsSpace(between previous: JSToken, and next: JSToken, in bytes: [UInt8]) -> Bool {
        let last = bytes[previous.end - 1], first = bytes[next.start]
        let startsWord = first.isIdentifierPart || first == UInt8(ascii: "\\")
        if startsWord, last.isIdentifierPart || previous.kind == .regex { return true }
        switch (last, first) {
        case (UInt8(ascii: "+"), UInt8(ascii: "+")), (UInt8(ascii: "-"), UInt8(ascii: "-")),
             (UInt8(ascii: "/"), UInt8(ascii: "/")), (UInt8(ascii: "/"), UInt8(ascii: "*")),
             (UInt8(ascii: "<"), UInt8(ascii: "!")):
            return true
        case (_, UInt8(ascii: ".")) where previous.kind == .number:
            // `1 .toString()` 去掉空格后点会成为小数点
            return bytes[previous.start..<previous.end].allSatisfy { $0.isASCIIDigit || $0 == UInt8(ascii: "_") }
        default:
            return false
        }
    }

    /// 源码在此处换行时，去掉换行会改变或破坏语句的划分（ECMA-262 §12.10）。
    static func needsNewline(after previous: JSToken, before next: JSToken) -> Bool {
        switch previous.kind {
        case .keyword(let keyword):
            if [.return, .throw, .break, .continue, .yield].contains(keyword) { return true }
            guard keyword.canEndExpression else { return false }
        case .punctuator(let punctuator):
            switch punctuator {
            case .closeBracket, .update: break
            case .closeParen: guard previous.endsExpression else { return false }
            case .closeBrace: break
            default: return false
            }
        case .identifier, .number, .string, .template, .regex:
            break
        default:
            return false
        }

        switch next.kind {
        case .identifier, .number, .string, .template, .regex:
            return true
        case .keyword(let keyword):
            switch keyword {
            case .in, .instanceof: return next.inClassBody
            case .else, .catch, .finally, .while:
                return !previous.isPunctuator(.closeBrace) || previous.endsExpression
            default: return true
            }
        case .punctuator(let punctuator):
            switch punctuator {
            case .openBrace, .not, .update, .other: return true
            // 类字段之间也靠换行分隔，`a\n*b() {}`、`a\n['b'] = 1`
            case .star, .openBracket: return next.inClassBody
            default: return false
            }
        default:
            return false
        }
    }
}

/// 按 token 打印美化结果。
private struct JSPrinter {

    /// 每层括号各自的 `:` 语境。
    private struct Scope {
        var isForHeader = false
        var hasBody = false
        var inCaseLabel = false
    }

    private let tokens: [JSToken]
    private let bytes: [UInt8]
    /// `nextCode[i]` 是 `i` 之后第一个非注释 token 的下标。
    private let nextCode: [Int]
    private var out: FormatterOutput
    private var scopes = [Scope()]
    private var previous: JSToken?
    private var lastWritten: JSToken?

    init(tokens: [JSToken], bytes: [UInt8], unit: String) {
        self.tokens = tokens
        self.bytes = bytes
        var nextCode = [Int](repeating: tokens.count, count: tokens.count)
        var next = tokens.count
        for index in tokens.indices.reversed() {
            nextCode[index] = next
            if !tokens[index].isComment { next = index }
        }
        self.nextCode = nextCode
        out = FormatterOutput(unit: unit, capacity: bytes.count * 3 / 2)
    }

    mutating func run() -> String {
        for index in tokens.indices {
            let token = tokens[index]
            breakLineIfSignificant(before: token, at: index)
            switch token.kind {
            case .hashbang, .lineComment:
                out.ensureSpace()
                write(token)
                out.newline()
            case .htmlCloseComment:
                out.newline()
                write(token)
                out.newline()
            case .blockComment:
                printBlockComment(token, at: index)
            case .string, .template, .regex, .number, .identifier:
                spaceBeforeAtom()
                write(token)
            case .keyword(let keyword):
                printKeyword(keyword, token)
            case .punctuator(let punctuator):
                printPunctuator(punctuator, token, at: index)
            }
            if !token.isComment { previous = token }
        }
        return out.finish()
    }

    // MARK: - 输出

    private mutating func write(_ token: JSToken) {
        if !out.atLineStart, out.last != 0x20, let lastWritten,
           JSSpacing.needsSpace(between: lastWritten, and: token, in: bytes) {
            out.ensureSpace()
        }
        out.write(bytes[token.start..<token.end])
        lastWritten = token
    }

    /// 源码中的换行在这里起分隔语句的作用时，照样换行。
    private mutating func breakLineIfSignificant(before token: JSToken, at index: Int) {
        guard token.newlineBefore, !out.atLineStart, let previous else { return }
        let next = token.isComment ? nextCode[index] : index
        guard next < tokens.count, JSSpacing.needsNewline(after: previous, before: tokens[next]) else { return }
        out.newline()
    }

    private var previousIsAtomLike: Bool {
        switch previous?.kind {
        case .identifier, .keyword, .number, .string, .template, .regex,
             .punctuator(.closeParen), .punctuator(.closeBracket):
            return true
        default:
            return false
        }
    }

    private mutating func spaceBeforeAtom() {
        if previousIsAtomLike { out.ensureSpace() }
    }

    private func nextCodeToken(after index: Int) -> JSToken? {
        nextCode[index] < tokens.count ? tokens[nextCode[index]] : nil
    }

    // MARK: - 各类 token

    private mutating func printBlockComment(_ token: JSToken, at index: Int) {
        if previousIsAtomLike { out.ensureSpace() }
        write(token)
        if token.containsNewline {
            out.newline()
        } else if let next = nextCodeToken(after: index) {
            switch next.kind {
            case .punctuator(.closeParen), .punctuator(.closeBracket), .punctuator(.semicolon),
                 .punctuator(.comma), .punctuator(.dot):
                break
            default:
                out.ensureSpace()
            }
        }
    }

    private mutating func printKeyword(_ keyword: JSKeyword, _ token: JSToken) {
        switch keyword {
        case .else, .catch, .finally:
            out.ensureSpace()
            write(token)
        case .default where previous?.kind == .keyword(.export):
            out.ensureSpace()
            write(token)
        case .case, .default:
            out.newline()
            write(token)
            scopes[scopes.count - 1].inCaseLabel = true
        case .in, .instanceof:
            out.ensureSpace()
            write(token)
            out.ensureSpace()
        default:
            spaceBeforeAtom()
            write(token)
        }
    }

    private mutating func printPunctuator(_ punctuator: JSPunctuator, _ token: JSToken, at index: Int) {
        switch punctuator {
        case .openBrace:
            printOpenBrace(token, at: index)
        case .closeBrace:
            printCloseBrace(token, at: index)
        case .openParen:
            if needsSpaceBeforeParen { out.ensureSpace() }
            write(token)
            scopes.append(Scope(isForHeader: previous?.kind == .keyword(.for)))
        case .openBracket:
            if case .keyword(let keyword)? = previous?.kind, keyword.precedesExpression || keyword == .of,
               keyword != .default, keyword != .extends {
                out.ensureSpace()
            }
            write(token)
            scopes.append(Scope())
        case .closeParen, .closeBracket:
            out.trimTrailingSpaces()
            write(token)
            scopes.removeLast()
        case .semicolon:
            out.trimTrailingSpaces()
            write(token)
            if scopes[scopes.count - 1].isForHeader {
                out.ensureSpace()
            } else {
                out.newline()
                scopes[scopes.count - 1].inCaseLabel = false
            }
        case .comma:
            out.trimTrailingSpaces()
            write(token)
            out.ensureSpace()
        case .colon:
            out.trimTrailingSpaces()
            if token.closesTernary {
                out.ensureSpace()
                write(token)
                out.ensureSpace()
            } else if scopes[scopes.count - 1].inCaseLabel {
                write(token)
                out.newline()
                scopes[scopes.count - 1].inCaseLabel = false
            } else {
                write(token)
                out.ensureSpace()
            }
        case .question, .arrow, .binary:
            printBinary(token)
        case .dot:
            out.trimTrailingSpaces()
            write(token)
        case .update:
            if token.startsOperand {
                spaceBeforeAtom()
            } else {
                out.trimTrailingSpaces()
            }
            write(token)
        case .ellipsis, .not:
            spaceBeforeAtom()
            write(token)
        case .sign:
            if token.startsOperand {
                if case .keyword? = previous?.kind { out.ensureSpace() }
                write(token)
            } else {
                printBinary(token)
            }
        case .star:
            printStar(token)
        case .other:
            write(token)
        }
    }

    private mutating func printBinary(_ token: JSToken) {
        out.ensureSpace()
        write(token)
        out.ensureSpace()
    }

    /// `function* f`、`yield* x` 贴着关键字；成员名前的 `*` 贴着名称；其余是乘号。
    private mutating func printStar(_ token: JSToken) {
        switch previous?.kind {
        case .keyword(.function), .keyword(.yield):
            out.trimTrailingSpaces()
            write(token)
            out.ensureSpace()
        case nil, .punctuator(.openBrace), .punctuator(.comma), .punctuator(.semicolon):
            write(token)
        default:
            if out.atLineStart {
                write(token)
            } else {
                printBinary(token)
            }
        }
    }

    private var needsSpaceBeforeParen: Bool {
        switch previous?.kind {
        case .punctuator(.closeParen), .punctuator(.closeBracket):
            return true
        case .keyword(let keyword):
            switch keyword {
            case .if, .for, .while, .switch, .catch, .with, .function, .of:
                return true
            default:
                return keyword.precedesExpression && keyword != .default && keyword != .extends
            }
        default:
            return false
        }
    }

    private mutating func printOpenBrace(_ token: JSToken, at index: Int) {
        switch previous?.kind {
        case .punctuator(.openParen), .punctuator(.openBracket), .punctuator(.dot):
            break
        default:
            out.ensureSpace()
        }
        write(token)
        let hasBody = nextCodeToken(after: index)?.isPunctuator(.closeBrace) != true
        scopes.append(Scope(hasBody: hasBody))
        if hasBody {
            out.newline()
            out.indent += 1
        }
    }

    private mutating func printCloseBrace(_ token: JSToken, at index: Int) {
        if scopes.removeLast().hasBody {
            out.indent -= 1
            out.newline()
        }
        write(token)
        guard let next = nextCodeToken(after: index) else { return }
        switch next.kind {
        case .keyword(.else), .keyword(.catch), .keyword(.finally), .keyword(.while):
            out.ensureSpace()
        case .punctuator(let punctuator):
            switch punctuator {
            case .semicolon, .comma, .closeParen, .closeBracket, .dot, .colon, .question:
                break
            case .binary, .sign, .star:
                out.ensureSpace()
            default:
                out.newline()
            }
        default:
            out.newline()
        }
    }
}
