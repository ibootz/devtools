import Foundation

enum SQLTokenKind: Equatable {
    case word
    case number
    case string
    case quotedIdentifier
    case lineComment
    case blockComment
    case punctuator
    case operatorSymbol
}

struct SQLToken: Equatable {
    let kind: SQLTokenKind
    let text: String
}

/// SQL 词法分析器：字符串、反引号标识符、注释、数字、关键字/标识符、运算符。
struct SQLTokenizer {
    let chars: [Character]
    var i: Int = 0

    init(_ input: String) {
        self.chars = Array(input)
    }

    private var n: Int { chars.count }

    private func isIdentStart(_ c: Character) -> Bool {
        c.isLetter || c == "_"
    }

    private func isIdentPart(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "_" || c == "$"
    }

    private func matchesExact(_ target: String, at idx: Int) -> Bool {
        let arr = Array(target)
        guard idx + arr.count <= n else { return false }
        for k in 0..<arr.count where chars[idx + k] != arr[k] {
            return false
        }
        return true
    }

    mutating func tokenize() throws -> [SQLToken] {
        var tokens: [SQLToken] = []
        while i < n {
            let c = chars[i]
            if c.isWhitespace {
                i += 1
                continue
            }
            if c == "-", i + 1 < n, chars[i + 1] == "-" {
                let start = i
                while i < n, !chars[i].isNewline { i += 1 }
                tokens.append(SQLToken(kind: .lineComment, text: String(chars[start..<i])))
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
                tokens.append(SQLToken(kind: .blockComment, text: String(chars[start..<i])))
                continue
            }
            if c == "'" || c == "\"" {
                tokens.append(SQLToken(kind: .string, text: try scanQuoted(quote: c, doubledEscape: true)))
                continue
            }
            if c == "`" {
                tokens.append(SQLToken(kind: .quotedIdentifier, text: try scanQuoted(quote: c, doubledEscape: true)))
                continue
            }
            if c == ":", i + 1 < n, isIdentStart(chars[i + 1]) {
                let start = i
                i += 2
                while i < n, isIdentPart(chars[i]) { i += 1 }
                tokens.append(SQLToken(kind: .word, text: String(chars[start..<i])))
                continue
            }
            if c == "@" {
                let start = i
                i += 1
                if i < n, chars[i] == "@" { i += 1 }
                while i < n, isIdentPart(chars[i]) { i += 1 }
                tokens.append(SQLToken(kind: .word, text: String(chars[start..<i])))
                continue
            }
            if c == "$", i + 1 < n, chars[i + 1].isNumber {
                let start = i
                i += 2
                while i < n, chars[i].isNumber { i += 1 }
                tokens.append(SQLToken(kind: .word, text: String(chars[start..<i])))
                continue
            }
            if c.isNumber {
                let start = i
                while i < n, chars[i].isNumber || chars[i] == "." || chars[i] == "x" || chars[i] == "X"
                    || ("a"..."f").contains(chars[i]) || ("A"..."F").contains(chars[i]) {
                    i += 1
                }
                tokens.append(SQLToken(kind: .number, text: String(chars[start..<i])))
                continue
            }
            if isIdentStart(c) {
                let start = i
                i += 1
                while i < n, isIdentPart(chars[i]) { i += 1 }
                tokens.append(SQLToken(kind: .word, text: String(chars[start..<i])))
                continue
            }
            if c == "?" {
                tokens.append(SQLToken(kind: .word, text: "?"))
                i += 1
                continue
            }
            if c == "(" || c == ")" || c == "," || c == ";" || c == "." || c == "[" || c == "]" {
                tokens.append(SQLToken(kind: .punctuator, text: String(c)))
                i += 1
                continue
            }
            let multi = ["<=>", "->>", "<=", ">=", "<>", "!=", "||", "::", "->", ":=", "!<", "!>"]
            var matched: String?
            for op in multi where matchesExact(op, at: i) {
                matched = op
                break
            }
            if let op = matched {
                tokens.append(SQLToken(kind: .operatorSymbol, text: op))
                i += op.count
                continue
            }
            if "=<>+-*/%&|^~!:".contains(c) {
                tokens.append(SQLToken(kind: .operatorSymbol, text: String(c)))
                i += 1
                continue
            }
            tokens.append(SQLToken(kind: .word, text: String(c)))
            i += 1
        }
        return tokens
    }

    private mutating func scanQuoted(quote: Character, doubledEscape: Bool) throws -> String {
        let start = i
        i += 1
        while i < n {
            let c = chars[i]
            if c == "\\" {
                i += 2
                continue
            }
            if c == quote {
                if doubledEscape, i + 1 < n, chars[i + 1] == quote {
                    i += 2
                    continue
                }
                i += 1
                return String(chars[start..<i])
            }
            i += 1
        }
        throw FormatterError.malformed("字符串未闭合")
    }
}

/// SQL 关键字集合。
enum SQLKeyword {
    static let all: Set<String> = [
        "SELECT", "FROM", "WHERE", "GROUP", "BY", "HAVING", "ORDER", "LIMIT", "OFFSET",
        "UNION", "ALL", "DISTINCT", "AS", "ON", "JOIN", "LEFT", "RIGHT", "INNER", "OUTER",
        "FULL", "CROSS", "NATURAL", "USING", "INSERT", "INTO", "VALUES", "UPDATE", "SET",
        "DELETE", "RETURNING", "CREATE", "TABLE", "VIEW", "INDEX", "ALTER", "DROP",
        "TEMPORARY", "TEMP", "IF", "NOT", "EXISTS", "PRIMARY", "KEY", "FOREIGN",
        "REFERENCES", "DEFAULT", "UNIQUE", "CONSTRAINT", "CHECK", "NULL", "IS", "IN",
        "LIKE", "BETWEEN", "AND", "OR", "CASE", "WHEN", "THEN", "ELSE", "END", "ASC",
        "DESC", "WITH", "RECURSIVE", "TRUE", "FALSE", "BEGIN", "COMMIT", "ROLLBACK",
        "TRANSACTION", "GRANT", "REVOKE", "TRUNCATE", "REPLACE", "MERGE", "EXPLAIN",
        "ANALYZE", "VACUUM", "PRAGMA", "SHOW", "DESCRIBE", "USE", "DATABASE", "SCHEMA",
        "COLUMN", "ADD", "MODIFY", "CHANGE", "RENAME", "TO", "CASCADE", "RESTRICT",
        "AUTO_INCREMENT", "UNSIGNED", "CHARSET", "COLLATE", "ENGINE", "COMMENT", "AFTER",
        "FIRST", "OVER", "PARTITION", "WINDOW", "LATERAL", "FETCH", "NEXT", "ONLY",
        "ROWS", "INTERVAL", "EXTRACT", "CURRENT_DATE", "CURRENT_TIMESTAMP", "CURRENT_TIME",
        "LOCALTIME", "LOCALTIMESTAMP", "ANY", "SOME", "CAST", "CONVERT",
        // 常用函数名
        "COUNT", "SUM", "AVG", "MIN", "MAX", "COALESCE", "NULLIF", "IFNULL", "GREATEST",
        "LEAST", "NOW", "UPPER", "LOWER", "TRIM", "LENGTH", "CHAR_LENGTH", "ROUND", "ABS",
        "FLOOR", "CEIL", "CEILING", "CONCAT", "SUBSTR", "SUBSTRING", "DATE_FORMAT",
        "GROUP_CONCAT", "JSON_OBJECT", "JSON_ARRAY", "JSON_EXTRACT",
        // 数据类型
        "VARCHAR", "CHAR", "TEXT", "NVARCHAR", "INT", "INTEGER", "BIGINT", "SMALLINT",
        "TINYINT", "DECIMAL", "NUMERIC", "FLOAT", "DOUBLE", "REAL", "BOOLEAN", "BOOL",
        "DATE", "DATETIME", "TIMESTAMP", "TIME", "BLOB", "JSON", "BIT", "ENUM", "SERIAL",
        "UUID"
    ]

    static let functionLike: Set<String> = [
        "COUNT", "SUM", "AVG", "MIN", "MAX", "COALESCE", "NULLIF", "IFNULL", "GREATEST",
        "LEAST", "CAST", "CONVERT", "NOW", "UPPER", "LOWER", "TRIM", "LENGTH",
        "CHAR_LENGTH", "ROUND", "ABS", "FLOOR", "CEIL", "CEILING", "CONCAT", "SUBSTR",
        "SUBSTRING", "DATE_FORMAT", "GROUP_CONCAT", "JSON_OBJECT", "JSON_ARRAY",
        "JSON_EXTRACT", "EXTRACT",
        "VARCHAR", "CHAR", "TEXT", "NVARCHAR", "INT", "INTEGER", "BIGINT", "SMALLINT",
        "TINYINT", "DECIMAL", "NUMERIC", "FLOAT", "DOUBLE", "REAL", "BOOLEAN", "BOOL",
        "DATE", "DATETIME", "TIMESTAMP", "TIME", "BLOB", "JSON", "BIT", "ENUM", "SERIAL",
        "UUID"
    ]

    static func isKeyword(_ text: String) -> Bool {
        all.contains(text)
    }

    static func isFunctionLike(_ text: String) -> Bool {
        functionLike.contains(text)
    }
}

/// SQL 美化 / 压缩逻辑。
/// 美化：关键字大写，主句换行缩进，字符串与注释原样保留，子查询与 CREATE TABLE 括号内分行。
/// 压缩：去多余空白与换行，保留字符串与注释。
enum SQLLogic {

    enum Clause {
        case none, select, from, whereClause, groupBy, having, orderBy, limit, offset, union,
             insert, values, update, set, delete, returning, join, on,
             createTable, createTableColumns, other
    }

    struct SavedState {
        let baseIndent: Int
        let clause: Clause
        let clauseParenDepth: Int
        let currentIndent: Int
    }

    enum ParenKind {
        case normal
        case subquery(SavedState)
        case createTable(SavedState)
    }

    static let commaBreakClauses: Set<Clause> = [
        .select, .from, .groupBy, .orderBy, .set, .values, .returning, .createTableColumns
    ]

    static let andOrBreakClauses: Set<Clause> = [.whereClause, .having, .on, .join]

    static let joinWords: Set<String> = ["LEFT", "RIGHT", "INNER", "OUTER", "FULL", "CROSS", "NATURAL", "JOIN"]

    // MARK: - Beautify

    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try FormatterText.requireNonEmpty(input)
        var tokenizer = SQLTokenizer(input)
        let toks = try tokenizer.tokenize()
        try validateBalanced(toks)
        let unit = options.indent.unit

        var out = ""
        var atLineStart = true
        var currentIndent = 0
        var baseIndent = 0
        var clause: Clause = .none
        var clauseParenDepth = 0
        var parenDepth = 0
        var prev: SQLToken?
        var noSpace = true
        var pendingCreateTable = false
        var parenStack: [ParenKind] = []

        func trimTrailingSpaces() {
            while out.last == " " { out.removeLast() }
        }
        func ensureSpace() {
            guard !atLineStart, let last = out.last else { return }
            if last != " " && last != "\n" { out.append(" ") }
        }
        func write(_ s: String) {
            if atLineStart {
                out += String(repeating: unit, count: currentIndent)
                atLineStart = false
            }
            out += s
        }
        func lineBreak(to level: Int) {
            trimTrailingSpaces()
            if !out.isEmpty && !out.hasSuffix("\n") { out.append("\n") }
            atLineStart = true
            currentIndent = max(0, level)
            noSpace = true
        }
        func writeAtom(_ text: String) {
            if !atLineStart && !noSpace { ensureSpace() }
            write(text)
            noSpace = false
        }
        func nextCodeIndex(after index: Int) -> Int? {
            var j = index + 1
            while j < toks.count {
                if toks[j].kind != .lineComment && toks[j].kind != .blockComment {
                    return j
                }
                j += 1
            }
            return nil
        }
        func isUnaryContext(_ token: SQLToken?) -> Bool {
            guard let t = token else { return true }
            switch t.kind {
            case .operatorSymbol:
                return true
            case .punctuator:
                return t.text == "(" || t.text == ","
            case .word:
                let up = t.text.uppercased()
                return SQLKeyword.isKeyword(up) && !SQLKeyword.isFunctionLike(up)
            default:
                return false
            }
        }

        var idx = 0
        while idx < toks.count {
            let tok = toks[idx]
            var advanceExtra = 0
            var lastConsumed = tok

            switch tok.kind {
            case .lineComment:
                if atLineStart {
                    write(tok.text)
                } else {
                    ensureSpace()
                    write(tok.text)
                }
                lineBreak(to: currentIndent)
                idx += 1
                continue

            case .blockComment:
                if atLineStart {
                    write(tok.text)
                } else {
                    ensureSpace()
                    write(tok.text)
                }
                noSpace = false
                prev = tok
                idx += 1
                continue

            case .punctuator:
                switch tok.text {
                case "(":
                    let i1 = nextCodeIndex(after: idx)
                    let nextUpper: String = {
                        guard let i1 = i1, toks[i1].kind == .word else { return "" }
                        return toks[i1].text.uppercased()
                    }()
                    if pendingCreateTable {
                        pendingCreateTable = false
                        if !atLineStart { ensureSpace() }
                        write("(")
                        noSpace = true
                        parenDepth += 1
                        let saved = SavedState(baseIndent: baseIndent, clause: clause, clauseParenDepth: clauseParenDepth, currentIndent: currentIndent)
                        parenStack.append(.createTable(saved))
                        clause = .createTableColumns
                        clauseParenDepth = parenDepth
                        lineBreak(to: baseIndent + 1)
                    } else if nextUpper == "SELECT" || nextUpper == "WITH" {
                        if !atLineStart && !noSpace {
                            if let p = prev, p.kind == .word {
                                let up = p.text.uppercased()
                                if !SQLKeyword.isKeyword(up) || SQLKeyword.isFunctionLike(up) {
                                    // 函数名/标识符后不空格
                                } else {
                                    ensureSpace()
                                }
                            } else {
                                ensureSpace()
                            }
                        }
                        write("(")
                        noSpace = true
                        parenDepth += 1
                        let saved = SavedState(baseIndent: baseIndent, clause: clause, clauseParenDepth: clauseParenDepth, currentIndent: currentIndent)
                        parenStack.append(.subquery(saved))
                        baseIndent = currentIndent + 1
                        clause = .none
                        clauseParenDepth = parenDepth
                        lineBreak(to: baseIndent)
                    } else {
                        if clause == .insert && parenDepth == 0 && !atLineStart {
                            ensureSpace()
                            write("(")
                        } else {
                            if !atLineStart && !noSpace {
                                if let p = prev, p.kind == .word {
                                    let up = p.text.uppercased()
                                    if SQLKeyword.isKeyword(up) && !SQLKeyword.isFunctionLike(up) {
                                        ensureSpace()
                                    }
                                } else {
                                    ensureSpace()
                                }
                            }
                            write("(")
                        }
                        noSpace = true
                        parenDepth += 1
                        parenStack.append(.normal)
                    }

                case ")":
                    let kind = parenStack.popLast() ?? .normal
                    switch kind {
                    case .createTable(let saved):
                        parenDepth = max(0, parenDepth - 1)
                        lineBreak(to: saved.baseIndent)
                        write(")")
                        noSpace = false
                        baseIndent = saved.baseIndent
                        clause = saved.clause
                        clauseParenDepth = saved.clauseParenDepth
                        currentIndent = saved.currentIndent
                    case .subquery(let saved):
                        parenDepth = max(0, parenDepth - 1)
                        lineBreak(to: saved.currentIndent)
                        write(")")
                        noSpace = false
                        baseIndent = saved.baseIndent
                        clause = saved.clause
                        clauseParenDepth = saved.clauseParenDepth
                        currentIndent = saved.currentIndent
                    case .normal:
                        parenDepth = max(0, parenDepth - 1)
                        trimTrailingSpaces()
                        write(")")
                        noSpace = false
                    }

                case ",":
                    trimTrailingSpaces()
                    write(",")
                    if parenDepth == clauseParenDepth && SQLLogic.commaBreakClauses.contains(clause) {
                        lineBreak(to: baseIndent + 1)
                    } else {
                        noSpace = false
                    }

                case ";":
                    trimTrailingSpaces()
                    write(";")
                    noSpace = false
                    if parenDepth == 0 {
                        clause = .none
                        clauseParenDepth = 0
                        baseIndent = 0
                        pendingCreateTable = false
                        lineBreak(to: 0)
                    }

                case ".":
                    trimTrailingSpaces()
                    write(".")
                    noSpace = true

                case "[":
                    trimTrailingSpaces()
                    write("[")
                    noSpace = true

                case "]":
                    trimTrailingSpaces()
                    write("]")
                    noSpace = false

                default:
                    writeAtom(tok.text)
                }

            case .operatorSymbol:
                let op = tok.text
                if op == "::" || op == "->" || op == "->>" {
                    trimTrailingSpaces()
                    write(op)
                    noSpace = true
                } else if op == "*" {
                    let nextIdx = nextCodeIndex(after: idx)
                    let nextText = nextIdx.map { toks[$0].text } ?? ""
                    if prev == nil || prev?.text == "(" || prev?.text == "." || nextText == ")" {
                        writeAtom("*")
                    } else {
                        ensureSpace()
                        write("*")
                        noSpace = false
                    }
                } else if (op == "-" || op == "+") && isUnaryContext(prev) {
                    if !atLineStart && !noSpace { ensureSpace() }
                    write(op)
                    noSpace = true
                } else {
                    if !atLineStart && !noSpace { ensureSpace() }
                    write(op)
                    noSpace = false
                }

            case .word:
                let upper = tok.text.uppercased()
                let i1 = nextCodeIndex(after: idx)
                let i2 = i1.flatMap { nextCodeIndex(after: $0) }
                let u1: String = {
                    guard let i1 = i1, toks[i1].kind == .word else { return "" }
                    return toks[i1].text.uppercased()
                }()
                let u2: String = {
                    guard let i2 = i2, toks[i2].kind == .word else { return "" }
                    return toks[i2].text.uppercased()
                }()

                if !SQLKeyword.isKeyword(upper) {
                    writeAtom(tok.text)
                } else {
                    switch upper {
                    case "SELECT":
                        lineBreak(to: baseIndent)
                        write("SELECT")
                        if ["DISTINCT", "ALL"].contains(u1), let ni = i1 {
                            write(" " + u1)
                            advanceExtra = ni - idx
                            lastConsumed = toks[ni]
                        }
                        lineBreak(to: baseIndent + 1)
                        clause = .select
                        clauseParenDepth = parenDepth

                    case "FROM":
                        lineBreak(to: baseIndent)
                        write("FROM")
                        lineBreak(to: baseIndent + 1)
                        clause = .from
                        clauseParenDepth = parenDepth

                    case "WHERE":
                        lineBreak(to: baseIndent)
                        write("WHERE")
                        lineBreak(to: baseIndent + 1)
                        clause = .whereClause
                        clauseParenDepth = parenDepth

                    case "HAVING":
                        lineBreak(to: baseIndent)
                        write("HAVING")
                        lineBreak(to: baseIndent + 1)
                        clause = .having
                        clauseParenDepth = parenDepth

                    case "GROUP":
                        if u1 == "BY", let ni = i1 {
                            lineBreak(to: baseIndent)
                            write("GROUP BY")
                            advanceExtra = ni - idx
                            lastConsumed = toks[ni]
                            lineBreak(to: baseIndent + 1)
                            clause = .groupBy
                            clauseParenDepth = parenDepth
                        } else {
                            writeAtom("GROUP")
                        }

                    case "ORDER":
                        if u1 == "BY", let ni = i1 {
                            lineBreak(to: baseIndent)
                            write("ORDER BY")
                            advanceExtra = ni - idx
                            lastConsumed = toks[ni]
                            lineBreak(to: baseIndent + 1)
                            clause = .orderBy
                            clauseParenDepth = parenDepth
                        } else {
                            writeAtom("ORDER")
                        }

                    case "LIMIT":
                        lineBreak(to: baseIndent)
                        write("LIMIT")
                        noSpace = false
                        clause = .limit
                        clauseParenDepth = parenDepth

                    case "OFFSET":
                        lineBreak(to: baseIndent)
                        write("OFFSET")
                        noSpace = false
                        clause = .offset
                        clauseParenDepth = parenDepth

                    case "UNION":
                        lineBreak(to: baseIndent)
                        write("UNION")
                        if u1 == "ALL", let ni = i1 {
                            write(" ALL")
                            advanceExtra = ni - idx
                            lastConsumed = toks[ni]
                        }
                        lineBreak(to: baseIndent)
                        clause = .none
                        clauseParenDepth = parenDepth

                    case "INSERT":
                        lineBreak(to: baseIndent)
                        if u1 == "INTO", let ni = i1 {
                            write("INSERT INTO")
                            advanceExtra = ni - idx
                            lastConsumed = toks[ni]
                        } else {
                            write("INSERT")
                        }
                        noSpace = false
                        clause = .insert
                        clauseParenDepth = parenDepth

                    case "VALUES":
                        lineBreak(to: baseIndent)
                        write("VALUES")
                        lineBreak(to: baseIndent + 1)
                        clause = .values
                        clauseParenDepth = parenDepth

                    case "UPDATE":
                        lineBreak(to: baseIndent)
                        write("UPDATE")
                        noSpace = false
                        clause = .update
                        clauseParenDepth = parenDepth

                    case "SET":
                        lineBreak(to: baseIndent)
                        write("SET")
                        lineBreak(to: baseIndent + 1)
                        clause = .set
                        clauseParenDepth = parenDepth

                    case "DELETE":
                        lineBreak(to: baseIndent)
                        if u1 == "FROM", let ni = i1 {
                            write("DELETE FROM")
                            advanceExtra = ni - idx
                            lastConsumed = toks[ni]
                        } else {
                            write("DELETE")
                        }
                        noSpace = false
                        clause = .delete
                        clauseParenDepth = parenDepth

                    case "RETURNING":
                        lineBreak(to: baseIndent)
                        write("RETURNING")
                        lineBreak(to: baseIndent + 1)
                        clause = .returning
                        clauseParenDepth = parenDepth

                    case "CREATE":
                        lineBreak(to: baseIndent)
                        if ["TEMP", "TEMPORARY"].contains(u1), u2 == "TABLE", let ni = i2 {
                            write("CREATE \(u1) TABLE")
                            advanceExtra = ni - idx
                            lastConsumed = toks[ni]
                            pendingCreateTable = true
                        } else if u1 == "TABLE", let ni = i1 {
                            write("CREATE TABLE")
                            advanceExtra = ni - idx
                            lastConsumed = toks[ni]
                            pendingCreateTable = true
                        } else {
                            write("CREATE")
                        }
                        noSpace = false
                        clause = .createTable
                        clauseParenDepth = parenDepth

                    case "ON":
                        writeAtom("ON")
                        clause = .on
                        clauseParenDepth = parenDepth

                    case "AND", "OR":
                        if parenDepth == clauseParenDepth && SQLLogic.andOrBreakClauses.contains(clause) {
                            lineBreak(to: baseIndent + 1)
                            write(upper)
                            noSpace = false
                        } else {
                            writeAtom(upper)
                        }

                    default:
                        if SQLLogic.joinWords.contains(upper) {
                            var parts: [String] = []
                            var j = idx
                            var ok = false
                            if upper == "JOIN" {
                                parts = ["JOIN"]
                                ok = true
                            } else {
                                var k = nextCodeIndex(after: idx)
                                while let kk = k, toks[kk].kind == .word,
                                      SQLLogic.joinWords.contains(toks[kk].text.uppercased()) {
                                    let w = toks[kk].text.uppercased()
                                    parts.append(w)
                                    j = kk
                                    if w == "JOIN" {
                                        ok = true
                                        break
                                    }
                                    k = nextCodeIndex(after: kk)
                                }
                            }
                            if ok && parts.last == "JOIN" {
                                let phrase = ([upper] + parts).joined(separator: " ")
                                lineBreak(to: baseIndent + 1)
                                write(phrase)
                                noSpace = false
                                advanceExtra = j - idx
                                lastConsumed = toks[j]
                                clause = .join
                                clauseParenDepth = parenDepth
                            } else {
                                writeAtom(upper)
                            }
                        } else {
                            writeAtom(upper)
                        }
                    }
                }

            case .number, .string, .quotedIdentifier:
                writeAtom(tok.text)
            }

            prev = lastConsumed
            idx += 1 + advanceExtra
        }

        while let last = out.last, last == " " || last == "\n" {
            out.removeLast()
        }
        return out
    }

    // MARK: - Minify

    static func minify(_ input: String) throws -> String {
        try FormatterText.requireNonEmpty(input)
        var tokenizer = SQLTokenizer(input)
        let toks = try tokenizer.tokenize()
        try validateBalanced(toks)

        var out = ""
        var prev: SQLToken?

        for tok in toks {
            switch tok.kind {
            case .lineComment:
                if !out.isEmpty, out.last != "\n" { out += " " }
                out += tok.text
                out += "\n"
                prev = tok
                continue
            case .blockComment:
                if !out.isEmpty, out.last != "\n" { out += " " }
                out += tok.text
                out += " "
                prev = tok
                continue
            default:
                break
            }
            if let p = prev, out.last != "\n", out.last != " " {
                if minifyNeedsSpace(p, tok) {
                    out += " "
                }
            }
            out += tok.text
            prev = tok
        }
        return out.trimmingCharacters(in: .newlines)
    }

    /// 校验 `()` 与 `[]` 配对，不平衡时抛出格式错误。
    static func validateBalanced(_ tokens: [SQLToken]) throws {
        var stack: [String] = []
        for t in tokens where t.kind == .punctuator {
            switch t.text {
            case "(":
                stack.append(")")
            case "[":
                stack.append("]")
            case ")", "]":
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

    private static func isAtomToken(_ t: SQLToken) -> Bool {
        switch t.kind {
        case .word, .number, .string, .quotedIdentifier:
            return true
        default:
            return false
        }
    }

    private static func isOperatorChar(_ c: Character) -> Bool {
        "+-*/%<>=!|&^~".contains(c)
    }

    static func minifyNeedsSpace(_ p: SQLToken, _ n: SQLToken) -> Bool {
        guard let pc = p.text.last, let nc = n.text.first else { return false }
        let pAtom = isAtomToken(p)
        let nAtom = isAtomToken(n)

        if pAtom && nAtom { return true }
        if p.kind == .punctuator, p.text == ")", nAtom { return true }
        if pAtom, n.kind == .punctuator, n.text == "(" {
            if p.kind == .word {
                let up = p.text.uppercased()
                return SQLKeyword.isKeyword(up) && !SQLKeyword.isFunctionLike(up)
            }
            return false
        }
        if p.kind == .word, SQLKeyword.isKeyword(p.text.uppercased()), n.kind == .operatorSymbol {
            return true
        }
        if p.kind == .operatorSymbol, n.kind == .operatorSymbol {
            return true
        }
        if isOperatorChar(pc) && isOperatorChar(nc) {
            return true
        }
        return false
    }
}
