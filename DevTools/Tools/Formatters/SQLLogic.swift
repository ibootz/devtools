import Foundation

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

    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let bytes = FormatterText.bytes(input)
        let tokens = try SQLTokenizer.tokenize(bytes)
        try validateBalanced(tokens)
        var printer = SQLPrinter(bytes: bytes, tokens: tokens, unit: options.indent.unit)
        return printer.print()
    }

    static func minify(_ input: String) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let bytes = FormatterText.bytes(input)
        let tokens = try SQLTokenizer.tokenize(bytes)
        try validateBalanced(tokens)

        var out = FormatterOutput(unit: "", capacity: bytes.count)
        var previous: SQLToken?
        for token in tokens {
            switch token.kind {
            case .directive:
                out.newline()
                out.write(bytes[token.range])
                out.newline()
            case .lineComment:
                out.ensureSpace()
                out.write(bytes[token.range])
                out.newline()
            case .blockComment:
                out.ensureSpace()
                out.write(bytes[token.range])
                out.ensureSpace()
            default:
                if let previous, needsNewline(previous, token) {
                    out.newline()
                } else if let previous, needsSpace(previous, token, bytes) {
                    out.ensureSpace()
                }
                out.write(bytes[token.range])
            }
            previous = token
        }
        return out.finish()
    }

    // MARK: - 共用规则

    /// 标准 SQL 里只有隔着换行的两个字符串才会拼接。
    static func needsNewline(_ previous: SQLToken, _ token: SQLToken) -> Bool {
        previous.kind == .string && token.kind == .string && token.hasNewlineBefore
    }

    /// `a<@b` 在 PostgreSQL 是运算符 `<@`，在 T-SQL 是 `<` 与变量 `@b`；原本相连就保持相连。
    static func mustTouch(_ previous: SQLToken, _ token: SQLToken) -> Bool {
        previous.upper == "<@" && token.touchesPrevious
    }

    private static func isAtom(_ token: SQLToken) -> Bool {
        switch token.kind {
        case .word, .number, .string, .quotedIdentifier: return true
        default: return false
        }
    }

    private static func needsSpace(_ previous: SQLToken, _ token: SQLToken, _ bytes: [UInt8]) -> Bool {
        if mustTouch(previous, token) { return false }
        let isPreviousKeyword = previous.kind == .word && !previous.upper.isEmpty
        if isAtom(token) {
            if isAtom(previous) || previous.upper == ")" || previous.upper == "]" { return true }
            // `< @v` 紧贴后会被读成运算符 `<@`，`: n` 紧贴后会被读成参数 `:n`
            return previous.upper == ":" || (previous.upper == "<" && bytes[token.range.lowerBound] == UInt8(ascii: "@"))
        }
        if token.upper == "(" {
            return isPreviousKeyword && !SQLKeyword.isFunctionLike(previous.upper)
        }
        if token.upper == "[" {
            return !token.touchesPrevious && isPreviousKeyword
        }
        if token.kind == .operatorSymbol {
            return previous.kind == .operatorSymbol || (isPreviousKeyword && token.upper != "..")
        }
        return false
    }

    /// 校验 `()` 与 `[]` 配对，不平衡时抛出格式错误。
    static func validateBalanced(_ tokens: [SQLToken]) throws {
        var stack: [String] = []
        for token in tokens where token.kind == .punctuator {
            switch token.upper {
            case "(":
                stack.append(")")
            case "[":
                stack.append("]")
            case ")", "]":
                guard let top = stack.popLast() else {
                    throw FormatterError.malformed("多余的 \(token.upper)")
                }
                if top != token.upper {
                    throw FormatterError.malformed("括号不匹配：期望 \(top)，实际 \(token.upper)")
                }
            default:
                break
            }
        }
        if let top = stack.last {
            throw FormatterError.malformed("括号未闭合：缺少 \(top)")
        }
    }
}

/// SQL 美化打印：逐 token 输出，用子句与括号状态决定换行和缩进。
private struct SQLPrinter {

    private enum Clause {
        case none, select, from, condition, list, plain, columnDefinitions
    }

    private struct Paren {
        enum Kind { case normal, subquery, createTable }
        let kind: Kind
        let baseIndent: Int
        let clause: Clause
        let clauseParenDepth: Int
        let indent: Int
    }

    private static let joinWords: Set<String> = ["LEFT", "RIGHT", "INNER", "OUTER", "FULL", "CROSS", "NATURAL", "JOIN"]

    private let bytes: [UInt8]
    private let tokens: [SQLToken]
    private let qualifiers: Set<String>
    private var out: FormatterOutput
    private var baseIndent = 0
    private var clause = Clause.none
    private var clauseParenDepth = 0
    private var parens: [Paren] = []
    private var noSpace = true
    private var pendingCreateTable = false
    private var isInsertTarget = false
    private var index = 0

    init(bytes: [UInt8], tokens: [SQLToken], unit: String) {
        self.bytes = bytes
        self.tokens = tokens
        out = FormatterOutput(unit: unit, capacity: bytes.count * 3 / 2)
        var qualifiers: Set<String> = []
        for (word, dot) in zip(tokens, tokens.dropFirst()) where !word.upper.isEmpty && word.kind == .word && dot.upper == "." {
            qualifiers.insert(word.upper)
        }
        self.qualifiers = qualifiers
    }

    mutating func print() -> String {
        while index < tokens.count {
            let token = tokens[index]
            switch token.kind {
            case .directive:
                lineBreak(to: 0)
                out.write(bytes[token.range])
                resetStatement()
            case .lineComment:
                out.ensureSpace()
                out.write(bytes[token.range])
                lineBreak(to: out.indent)
            case .blockComment:
                out.ensureSpace()
                out.write(bytes[token.range])
                noSpace = false
            case .punctuator:
                printPunctuator(token)
            case .operatorSymbol:
                printOperator(token)
            case .word where !token.upper.isEmpty && !isName(token):
                printKeyword(token)
            case .word, .number, .string, .quotedIdentifier:
                printAtom(token)
            }
            index += 1
        }
        return out.finish()
    }

    // MARK: - 基础输出

    private var previous: SQLToken? { index > 0 ? tokens[index - 1] : nil }

    /// 紧邻的下一个关键字。中间隔着注释时返回空串，避免把注释并进短语里丢掉。
    private func keyword(at offset: Int) -> String {
        index + offset < tokens.count && tokens[index + offset].kind == .word ? tokens[index + offset].upper : ""
    }

    private mutating func lineBreak(to level: Int) {
        out.newline()
        out.indent = max(0, level)
        noSpace = true
    }

    private mutating func space() {
        if !noSpace { out.ensureSpace() }
    }

    private mutating func writeAtom(_ text: String) {
        space()
        out.write(text: text)
        noSpace = false
    }

    private mutating func printAtom(_ token: SQLToken) {
        if let previous {
            if SQLLogic.needsNewline(previous, token) {
                lineBreak(to: out.indent)
            } else if SQLLogic.mustTouch(previous, token) {
                noSpace = true
            }
        }
        space()
        out.write(bytes[token.range])
        noSpace = false
    }

    /// 关键字被当作名称使用。表名与别名在部分数据库里区分大小写，不能改成大写。
    private func isName(_ token: SQLToken) -> Bool {
        if index + 1 < tokens.count, tokens[index + 1].upper == "." || qualifiers.contains(token.upper) { return true }
        guard let previous else { return false }
        switch previous.upper {
        case ".":
            return true
        case "FROM", "JOIN", "INTO", "UPDATE", "TABLE":
            return !["SELECT", "WITH", "LATERAL", "ONLY", "IF", "VALUES", "TABLE", "SET", "ON", "EXISTS"].contains(token.upper)
        case "AS":
            if ["SELECT", "WITH", "VALUES", "BEGIN"].contains(token.upper) { return false }
            // CAST(x AS CHAR) 里是类型，不是别名
            return clause == .select && parens.count == clauseParenDepth
        default:
            return false
        }
    }

    // MARK: - 标点与运算符

    private mutating func printPunctuator(_ token: SQLToken) {
        switch token.upper {
        case "(":
            openParen()
        case ")":
            closeParen()
        case ",":
            out.trimTrailingSpaces()
            out.write(",")
            noSpace = false
            if parens.count == clauseParenDepth, [.select, .from, .list, .columnDefinitions].contains(clause) {
                lineBreak(to: baseIndent + 1)
            }
        case ";":
            out.trimTrailingSpaces()
            out.write(";")
            noSpace = false
            if parens.isEmpty { resetStatement() }
        case "[":
            if !token.touchesPrevious { space() }
            out.write("[")
            noSpace = true
        case ".":
            out.trimTrailingSpaces()
            out.write(".")
            noSpace = true
        default:
            out.trimTrailingSpaces()
            out.write(bytes[token.range])
            noSpace = false
        }
    }

    private mutating func resetStatement() {
        clause = .none
        clauseParenDepth = 0
        baseIndent = 0
        pendingCreateTable = false
        lineBreak(to: 0)
    }

    private mutating func openParen() {
        let next = keyword(at: 1)
        let kind: Paren.Kind = pendingCreateTable ? .createTable : next == "SELECT" || next == "WITH" ? .subquery : .normal
        // 函数名与普通标识符后不空格，关键字与运算符后空格
        let isCall = previous?.kind == .word && (previous!.upper.isEmpty || SQLKeyword.isFunctionLike(previous!.upper))
        if kind == .createTable || !isCall || (kind == .normal && clause == .plain && parens.isEmpty && isInsertTarget) { space() }
        out.write("(")
        parens.append(Paren(kind: kind, baseIndent: baseIndent, clause: clause, clauseParenDepth: clauseParenDepth, indent: out.indent))
        noSpace = true
        switch kind {
        case .normal:
            break
        case .createTable:
            pendingCreateTable = false
            clause = .columnDefinitions
            clauseParenDepth = parens.count
            lineBreak(to: baseIndent + 1)
        case .subquery:
            baseIndent = out.indent + 1
            clause = .none
            clauseParenDepth = parens.count
            lineBreak(to: baseIndent)
        }
    }

    private mutating func closeParen() {
        guard let paren = parens.popLast() else { return }
        if paren.kind == .normal {
            out.trimTrailingSpaces()
        } else {
            lineBreak(to: paren.kind == .createTable ? paren.baseIndent : paren.indent)
        }
        out.write(")")
        noSpace = false
        if paren.kind != .normal {
            baseIndent = paren.baseIndent
            clause = paren.clause
            clauseParenDepth = paren.clauseParenDepth
            out.indent = paren.indent
        }
    }

    private mutating func printOperator(_ token: SQLToken) {
        switch token.upper {
        case "::", "->", "->>", "..":
            out.trimTrailingSpaces()
            out.write(text: token.upper)
            noSpace = true
        case "-", "+", "~", "@":
            let isUnary = isUnaryContext
            // `- -1` 贴在一起会变成注释
            if previous?.kind == .operatorSymbol { noSpace = false }
            space()
            out.write(text: token.upper)
            noSpace = isUnary
        default:
            if previous?.kind == .operatorSymbol { noSpace = false }
            space()
            out.write(bytes[token.range])
            noSpace = false
        }
    }

    private var isUnaryContext: Bool {
        guard let previous else { return true }
        switch previous.kind {
        case .operatorSymbol: return true
        case .punctuator: return previous.upper == "(" || previous.upper == ","
        case .word: return !previous.upper.isEmpty && !SQLKeyword.isFunctionLike(previous.upper)
        default: return false
        }
    }

    // MARK: - 关键字

    /// 主句关键字：另起一行；`bodyOnNewLine` 时其后内容再换行缩进。
    private mutating func startClause(
        _ text: String, _ newClause: Clause, consuming extra: Int = 0, bodyOnNewLine: Bool = true, level: Int = 0
    ) {
        lineBreak(to: baseIndent + level)
        out.write(text: text)
        noSpace = false
        clause = newClause
        clauseParenDepth = parens.count
        isInsertTarget = false
        index += extra
        if bodyOnNewLine { lineBreak(to: baseIndent + 1) }
    }

    private mutating func printKeyword(_ token: SQLToken) {
        let next = keyword(at: 1)
        switch token.upper {
        case "SELECT":
            let hasModifier = next == "DISTINCT" || next == "ALL"
            startClause(hasModifier ? "SELECT " + next : "SELECT", .select, consuming: hasModifier ? 1 : 0)
        case "FROM":
            startClause("FROM", .from)
        case "WHERE", "HAVING":
            startClause(token.upper, .condition)
        case "GROUP" where next == "BY", "ORDER" where next == "BY":
            startClause(token.upper + " BY", .list, consuming: 1)
        case "LIMIT", "OFFSET":
            startClause(token.upper, .plain, bodyOnNewLine: false)
        case "UNION":
            startClause(next == "ALL" ? "UNION ALL" : "UNION", .none, consuming: next == "ALL" ? 1 : 0, bodyOnNewLine: false)
            lineBreak(to: baseIndent)
        case "INSERT":
            startClause(next == "INTO" ? "INSERT INTO" : "INSERT", .plain, consuming: next == "INTO" ? 1 : 0, bodyOnNewLine: false)
            isInsertTarget = true
        case "VALUES", "SET", "RETURNING":
            startClause(token.upper, .list)
        case "UPDATE":
            startClause("UPDATE", .plain, bodyOnNewLine: false)
        case "DELETE":
            startClause(next == "FROM" ? "DELETE FROM" : "DELETE", .plain, consuming: next == "FROM" ? 1 : 0, bodyOnNewLine: false)
        case "CREATE":
            let isTemporary = (next == "TEMP" || next == "TEMPORARY") && keyword(at: 2) == "TABLE"
            let text = isTemporary ? "CREATE \(next) TABLE" : next == "TABLE" ? "CREATE TABLE" : "CREATE"
            startClause(text, .plain, consuming: isTemporary ? 2 : next == "TABLE" ? 1 : 0, bodyOnNewLine: false)
            pendingCreateTable = isTemporary || next == "TABLE"
        case "ON":
            writeAtom("ON")
            clause = .condition
            clauseParenDepth = parens.count
        case "AND" where parens.count == clauseParenDepth && clause == .condition,
             "OR" where parens.count == clauseParenDepth && clause == .condition:
            lineBreak(to: baseIndent + 1)
            writeAtom(token.upper)
        case let word where SQLPrinter.joinWords.contains(word):
            printJoin(word)
        default:
            writeAtom(token.upper)
        }
    }

    private mutating func printJoin(_ word: String) {
        var phrase = word
        var count = 0
        while !phrase.hasSuffix("JOIN"), SQLPrinter.joinWords.contains(keyword(at: count + 1)) {
            count += 1
            phrase += " " + keyword(at: count)
        }
        guard phrase.hasSuffix("JOIN") else {
            writeAtom(word)
            return
        }
        startClause(phrase, .condition, consuming: count, bodyOnNewLine: false, level: 1)
    }
}
