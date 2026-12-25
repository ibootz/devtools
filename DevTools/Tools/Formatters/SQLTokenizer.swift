import Foundation

enum SQLTokenKind: Equatable {
    case word
    case number
    case string
    case quotedIdentifier
    case lineComment
    case blockComment
    /// 必须独占一行的客户端指令：T-SQL 的 `GO`、MySQL 的 `DELIMITER //`、psql 的 `\c db`、Oracle 的 `/`。
    case directive
    case punctuator
    case operatorSymbol
}

struct SQLToken: Equatable {
    let kind: SQLTokenKind
    let range: Range<Int>
    /// 关键字、标点、运算符的大写写法，其余为空串。
    var upper = ""
    /// 与前一个 token 之间有换行。
    var hasNewlineBefore = false
    /// 与前一个 token 之间没有空白。
    var touchesPrevious = false
}

/// SQL 词法分析器，兼容常见方言。
struct SQLTokenizer {
    let bytes: [UInt8]
    /// 反斜杠是否在引号内起转义作用：MySQL 起，标准 SQL 不起。
    private let backslashEscapes: Bool
    private var i = 0
    private var tokens: [SQLToken] = []
    /// 引号外出现了反斜杠，多半是转义规则猜错了。
    private var hasStrayBackslash = false

    /// 按长度从长到短匹配。
    private static let operators: [[StaticString]] = [
        ["!~~*", "-|-"],
        ["->>", "#>>", "<=>", "!~~", "!~*", "~~*", "||/", "<->", "<#>", "<<=", ">>=", "@@@"],
        ["->", "#>", "#-", "@>", "<@", "@@", "@?", "?|", "?&", "|/", "||", "!~", "~~", "~*", "~=", "^@",
         "&&", "&<", "&>", "<<", ">>", "<=", ">=", "<>", "!=", "==", "::", ":=", "=>", "!<", "!>", "//",
         "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "**", ".."]
    ]

    private init(_ bytes: [UInt8], backslashEscapes: Bool) {
        self.bytes = bytes
        self.backslashEscapes = backslashEscapes
    }

    /// 先按标准 SQL 解析。源码若用了 `\'` 转义，引号会错位，必然解析不通或在引号外剩下反斜杠，此时改按转义解析。
    static func tokenize(_ bytes: [UInt8]) throws -> [SQLToken] {
        var standard = SQLTokenizer(bytes, backslashEscapes: false)
        let result = Result { try standard.run() }
        if case .success(let tokens) = result, !standard.hasStrayBackslash { return tokens }
        guard bytes.contains(UInt8(ascii: "\\")) else { return try result.get() }
        var escaping = SQLTokenizer(bytes, backslashEscapes: true)
        return try (try? escaping.run()) ?? result.get()
    }

    private var n: Int { bytes.count }

    private func byte(at index: Int) -> UInt8 { index >= 0 && index < n ? bytes[index] : 0 }

    private func starts(with text: StaticString, at index: Int) -> Bool {
        let length = text.utf8CodeUnitCount
        guard index + length <= n else { return false }
        for k in 0..<length where bytes[index + k] != text.utf8Start[k] { return false }
        return true
    }

    /// 从 `index` 起的空白长度。除 ASCII 空白外还认不换行空格、全角空格与 BOM，它们常由复制粘贴带入。
    private func spaceLength(at index: Int) -> Int {
        switch bytes[index] {
        case 0x20, 0x09...0x0D: return 1
        case 0xC2 where byte(at: index + 1) == 0xA0: return 2
        case 0xE3 where byte(at: index + 1) == 0x80 && byte(at: index + 2) == 0x80: return 3
        case 0xEF where byte(at: index + 1) == 0xBB && byte(at: index + 2) == 0xBF: return 3
        default: return 0
        }
    }

    private func wordEnd(from start: Int) -> Int {
        var end = start
        while end < n {
            if bytes[end].isIdentifierPart, spaceLength(at: end) == 0 {
                end += 1
            } else if bytes[end] == UInt8(ascii: "#"), end > start,
                      [UInt8(ascii: ","), UInt8(ascii: ")"), UInt8(ascii: "."), UInt8(ascii: "=")].contains(byte(at: end + 1)) {
                end += 1 // Oracle 列名可以带 #，如 serial#
            } else {
                break
            }
        }
        return end
    }

    private func lineEnd(from start: Int) -> Int {
        bytes[start...].firstIndex(where: \.isLineBreak) ?? n
    }

    // MARK: - 主循环

    private mutating func run() throws -> [SQLToken] {
        tokens.reserveCapacity(n / 5)
        var hasNewline = true
        var bracketDepth = 0
        while i < n {
            let space = spaceLength(at: i)
            if space > 0 {
                if bytes[i].isLineBreak { hasNewline = true }
                i += space
                continue
            }
            let start = i
            let kind = try scanToken(isFirstOnLine: hasNewline, bracketDepth: bracketDepth)
            var token = SQLToken(kind: kind, range: start..<i)
            token.hasNewlineBefore = hasNewline
            token.touchesPrevious = tokens.last?.range.upperBound == start
            switch kind {
            case .word:
                let word = String(decoding: bytes[start..<i], as: UTF8.self).uppercased()
                if SQLKeyword.isKeyword(word) { token.upper = word }
            case .punctuator, .operatorSymbol:
                token.upper = String(decoding: bytes[start..<i], as: UTF8.self)
                if token.upper == "[" { bracketDepth += 1 }
                if token.upper == "]" { bracketDepth = max(0, bracketDepth - 1) }
            default:
                break
            }
            tokens.append(token)
            hasNewline = false
        }
        return tokens
    }

    private mutating func scanToken(isFirstOnLine: Bool, bracketDepth: Int) throws -> SQLTokenKind {
        let c = bytes[i]
        let next = byte(at: i + 1)
        if isFirstOnLine, let end = directiveEnd() {
            i = end
            return .directive
        }
        switch c {
        case UInt8(ascii: "-") where next == UInt8(ascii: "-"):
            i = lineEnd(from: i)
            return .lineComment
        case UInt8(ascii: "/") where next == UInt8(ascii: "*"):
            try skipBlockComment()
            return .blockComment
        case UInt8(ascii: "#"):
            if let kind = scanHash() { return kind }
        case UInt8(ascii: "'"):
            try skipQuoted(c, escapes: backslashEscapes)
            return .string
        case UInt8(ascii: "\""):
            try skipQuoted(c, escapes: backslashEscapes)
            return .string
        case UInt8(ascii: "`"):
            try skipQuoted(c, escapes: false)
            return .quotedIdentifier
        case UInt8(ascii: "$"):
            if let end = dollarQuoteEnd() {
                i = end
                return .string
            }
            if skipTemplate("{", "}", at: i + 1) { return .word }
            i = max(i + 1, wordEnd(from: i))
            return .word
        case UInt8(ascii: "{"):
            if skipTemplate("{{", "}}", at: i) || skipTemplate("{%", "%}", at: i) { return .word }
            i += 1
            return .word
        case UInt8(ascii: "}"):
            i += 1
            return .word
        case UInt8(ascii: ":") where next.isIdentifierPart && !(next.isASCIIDigit && tokens.last.map(isOperand) == true):
            i = wordEnd(from: i + 1)
            return .word
        case UInt8(ascii: "@"):
            let nameStart = next == UInt8(ascii: "@") ? i + 2 : i + 1
            if byte(at: nameStart).isIdentifierPart || byte(at: nameStart) == UInt8(ascii: "`") {
                i = nameStart
                if bytes[i] == UInt8(ascii: "`") { try skipQuoted(bytes[i], escapes: false) } else { i = wordEnd(from: i) }
                return .word
            }
        case UInt8(ascii: "."):
            if next.isASCIIDigit, !(tokens.last.map { $0.range.upperBound == i && isOperand($0) } ?? false) {
                return scanNumber()
            }
            if next != UInt8(ascii: ".") {
                i += 1
                return .punctuator
            }
        case UInt8(ascii: "["):
            if let end = bracketIdentifierEnd(bracketDepth: bracketDepth) {
                i = end
                return .quotedIdentifier
            }
            i += 1
            return .punctuator
        case UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: ","), UInt8(ascii: ";"), UInt8(ascii: "]"):
            i += 1
            return .punctuator
        case UInt8(ascii: "%"):
            if skipPercentPlaceholder() { return .word }
        case UInt8(ascii: "?"):
            // `?||x` 是占位符后接拼接，不是 `?|`
            if next != UInt8(ascii: "|") && next != UInt8(ascii: "&") || byte(at: i + 2) == next {
                i += 1
                return .word
            }
        case UInt8(ascii: "\\"):
            hasStrayBackslash = true
            i = max(i + 1, wordEnd(from: i + 1))
            return .word
        default:
            if c.isASCIIDigit { return scanNumber() }
            if c.isIdentifierPart { return try scanWord() }
        }
        return scanOperator()
    }

    // MARK: - 单词、数字与运算符

    private mutating func scanWord() throws -> SQLTokenKind {
        let start = i
        i = wordEnd(from: i)
        guard byte(at: i) == UInt8(ascii: "'") else { return .word }
        let prefix = String(decoding: bytes[start..<i], as: UTF8.self).uppercased()
        // E'…'、N'…'、X'…'、_utf8'…' 是同一个字面量；LIKE'…' 则是关键字后接字符串
        if SQLKeyword.isKeyword(prefix) { return .word }
        if prefix == "Q" || prefix == "NQ", let end = oracleQuoteEnd() {
            i = end
        } else {
            try skipQuoted(bytes[i], escapes: backslashEscapes || prefix == "E")
        }
        return .string
    }

    private mutating func scanNumber() -> SQLTokenKind {
        if bytes[i] == UInt8(ascii: "0"), byte(at: i + 1) | 0x20 == UInt8(ascii: "x") {
            i = wordEnd(from: i)
            return .number
        }
        while byte(at: i).isASCIIDigit || byte(at: i) == UInt8(ascii: "_") { i += 1 }
        if byte(at: i) == UInt8(ascii: "."), byte(at: i + 1) != UInt8(ascii: ".") {
            i += 1
            while byte(at: i).isASCIIDigit || byte(at: i) == UInt8(ascii: "_") { i += 1 }
        }
        if byte(at: i) | 0x20 == UInt8(ascii: "e") {
            let sign = byte(at: i + 1)
            let digits = sign == UInt8(ascii: "+") || sign == UInt8(ascii: "-") ? i + 2 : i + 1
            if byte(at: digits).isASCIIDigit {
                i = digits
                while byte(at: i).isASCIIDigit { i += 1 }
            }
        }
        // `10L`、`2fa_codes` 这类后缀或以数字开头的名称
        i = wordEnd(from: i)
        return .number
    }

    private mutating func scanOperator() -> SQLTokenKind {
        for group in SQLTokenizer.operators {
            for text in group where starts(with: text, at: i) {
                let end = i + text.utf8CodeUnitCount
                // `||/* 注释 */` 里的 `/` 属于注释
                if starts(with: "/*", at: end - 1) || starts(with: "--", at: end - 1) { continue }
                i = end
                return .operatorSymbol
            }
        }
        i += 1
        while i < n, bytes[i] & 0xC0 == 0x80 { i += 1 }
        return .operatorSymbol
    }

    /// 能作为运算对象结尾的 token：其后的 `.5`、`[1]`、`%` 是访问或运算，不是新的开头。
    private func isOperand(_ token: SQLToken) -> Bool {
        switch token.kind {
        case .word: return token.upper.isEmpty || SQLKeyword.isFunctionLike(token.upper)
        case .number, .string, .quotedIdentifier: return true
        case .punctuator: return token.upper == ")" || token.upper == "]"
        default: return false
        }
    }

    // MARK: - 引号与注释

    /// 跳过引号包裹的内容；引号写两遍表示引号本身。
    private mutating func skipQuoted(_ quote: UInt8, escapes: Bool) throws {
        i += 1
        while i < n {
            let c = bytes[i]
            if c == UInt8(ascii: "\\"), escapes {
                i += 2
            } else if c == quote {
                i += 1
                guard i < n, bytes[i] == quote else { return }
                i += 1
            } else {
                i += 1
            }
        }
        throw FormatterError.malformed("字符串未闭合")
    }

    /// PostgreSQL 的 `$$ … $$` 与 `$tag$ … $tag$`。
    private func dollarQuoteEnd() -> Int? {
        var tagEnd = i + 1
        while tagEnd < n, bytes[tagEnd].isIdentifierPart, bytes[tagEnd] != UInt8(ascii: "$") { tagEnd += 1 }
        guard byte(at: tagEnd) == UInt8(ascii: "$"), !byte(at: i + 1).isASCIIDigit else { return nil }
        let tag = bytes[i...tagEnd]
        var search = tagEnd + 1
        while let end = FormatterText.find("$", in: bytes, from: search) {
            if bytes[end...].starts(with: tag) { return end + tag.count }
            search = end + 1
        }
        return nil
    }

    /// Oracle 的 `q'[…]'`，`i` 停在引号上。
    private func oracleQuoteEnd() -> Int? {
        guard i + 1 < n, !bytes[i + 1].isMarkupSpace, bytes[i + 1] != UInt8(ascii: "'") else { return nil }
        let close: UInt8
        switch bytes[i + 1] {
        case UInt8(ascii: "["): close = UInt8(ascii: "]")
        case UInt8(ascii: "("): close = UInt8(ascii: ")")
        case UInt8(ascii: "{"): close = UInt8(ascii: "}")
        case UInt8(ascii: "<"): close = UInt8(ascii: ">")
        case let other: close = other
        }
        var search = i + 2
        while let end = FormatterText.find("'", in: bytes, from: search) {
            if end > i + 2, bytes[end - 1] == close { return end + 1 }
            search = end + 1
        }
        return nil
    }

    /// 标准 SQL 的块注释可以嵌套，MySQL 不可以；按嵌套找不到结尾时退回不嵌套。
    private mutating func skipBlockComment() throws {
        guard let firstEnd = FormatterText.find("*/", in: bytes, from: i + 2) else {
            throw FormatterError.malformed("块注释未闭合（缺少 */）")
        }
        var depth = 1
        var j = i + 2
        if let nested = FormatterText.find("/*", in: bytes, from: j), nested < firstEnd {
            while j + 1 < n {
                if starts(with: "/*", at: j) {
                    depth += 1
                    j += 2
                } else if starts(with: "*/", at: j) {
                    depth -= 1
                    j += 2
                    if depth == 0 {
                        i = j
                        return
                    }
                } else {
                    j += 1
                }
            }
        }
        i = firstEnd + 2
    }

    /// `#` 有四种含义：PostgreSQL 的 `#>` 类运算符、MyBatis 的 `#{…}`、T-SQL 的临时表 `#t`、MySQL 的行注释。
    /// 分不清时按行注释处理：整行原样保留，任何方言下都不会改变含义。
    private mutating func scanHash() -> SQLTokenKind? {
        if skipTemplate("{", "}", at: i + 1) { return .word }
        let previous = tokens.last
        if starts(with: "#>", at: i) || starts(with: "#-", at: i), let previous, isOperand(previous) { return nil }
        let nameStart = byte(at: i + 1) == UInt8(ascii: "#") ? i + 2 : i + 1
        if byte(at: nameStart).isIdentifierPart, let previous,
           ["FROM", "JOIN", "INTO", "TABLE", "UPDATE", "EXISTS", "DELETE"].contains(previous.upper) {
            i = wordEnd(from: nameStart)
            return .word
        }
        i = lineEnd(from: i)
        return .lineComment
    }

    // MARK: - 方言写法

    /// `[order details]` 是 T-SQL 标识符，`a[1]`、`ARRAY[…]` 是下标或数组。
    private func bracketIdentifierEnd(bracketDepth: Int) -> Int? {
        guard bracketDepth == 0 else { return nil }
        if let last = tokens.last {
            if last.range.upperBound == i, isOperand(last) { return nil }
            if last.kind == .word, bytes[last.range].elementsEqual("array".utf8, by: { $0.asciiLowercased == $1 }) { return nil }
        }
        let first = byte(at: i + 1)
        guard !first.isASCIIDigit, ![UInt8(ascii: "'"), UInt8(ascii: "\""), UInt8(ascii: "["), UInt8(ascii: "]"),
                                      UInt8(ascii: "("), UInt8(ascii: "-")].contains(first) else { return nil }
        var end = i + 1
        while end < n, !bytes[end].isLineBreak {
            if bytes[end] == UInt8(ascii: "]") {
                guard byte(at: end + 1) == UInt8(ascii: "]") else { return end + 1 }
                end += 1
            }
            end += 1
        }
        return nil
    }

    /// 模板占位符（MyBatis `${…}`、Jinja `{{ … }}`）整体保留，不跨行。
    private mutating func skipTemplate(_ open: StaticString, _ close: StaticString, at start: Int) -> Bool {
        guard starts(with: open, at: start),
              let end = FormatterText.find(close, in: bytes, from: start + open.utf8CodeUnitCount, to: lineEnd(from: start)) else {
            return false
        }
        i = end + close.utf8CodeUnitCount
        return true
    }

    /// 驱动占位符 `%s` 与 `%(name)s`。前面是运算对象时 `%` 是取余。
    private mutating func skipPercentPlaceholder() -> Bool {
        if let last = tokens.last, isOperand(last) { return false }
        var end = i + 1
        if byte(at: end) == UInt8(ascii: "(") {
            end = wordEnd(from: end + 1)
            guard byte(at: end) == UInt8(ascii: ")") else { return false }
            end += 1
        }
        guard byte(at: end) == UInt8(ascii: "s") || byte(at: end) == UInt8(ascii: "d"),
              !byte(at: end + 1).isIdentifierPart else { return false }
        i = end + 1
        return true
    }

    /// 当前行若是客户端指令，返回行尾。
    private func directiveEnd() -> Int? {
        switch bytes[i] | 0x20 {
        case UInt8(ascii: "g"), UInt8(ascii: "d"), UInt8(ascii: "/"), UInt8(ascii: "\\") | 0x20: break
        default: return nil
        }
        var end = lineEnd(from: i)
        while end > i, bytes[end - 1].isMarkupSpace { end -= 1 }
        let line = bytes[i..<end]
        switch bytes[i] {
        case UInt8(ascii: "\\"):
            return tokens.isEmpty || tokens.last?.kind == .directive || tokens.last?.upper == ";" ? end : nil
        case UInt8(ascii: "/"):
            return line.count == 1 && tokens.last?.upper == ";" ? end : nil
        default:
            guard line.count < 40 else { return nil }
            let words = String(decoding: line, as: UTF8.self).uppercased().split(separator: " ")
            if words[0] == "GO", words.count == 1 || (words.count == 2 && Int(words[1]) != nil) { return end }
            return words[0] == "DELIMITER" && words.count == 2 ? end : nil
        }
    }
}
