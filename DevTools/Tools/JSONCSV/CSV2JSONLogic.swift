import Foundation

enum CSV2JSONError: LocalizedError, Equatable {
    case emptyInput
    case invalidDelimiter(String)
    /// 引号字段未闭合；offset 为按 Character 计数的偏移（从 0 起）。
    case unterminatedQuotedField(offset: Int)
    /// 闭合引号之后出现既不是分隔符也不是换行的字符。
    case unexpectedCharacterAfterQuote(offset: Int)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "CSV 输入为空"
        case .invalidDelimiter(let delimiter):
            return "无效的分隔符：\(delimiter)（须为单个字符，且不能是引号或换行）"
        case .unterminatedQuotedField(let offset):
            return "CSV 语法错误：引号字段未闭合（偏移 \(offset)）"
        case .unexpectedCharacterAfterQuote(let offset):
            return "CSV 语法错误：闭合引号后存在非法字符（偏移 \(offset)）"
        }
    }
}

/// 自写的 RFC 4180 CSV 解析与 JSON 转换：
/// - 引号字段支持 `""` 转义与字段内换行（引号内换行原样保留）；
/// - 行分隔符兼容 CRLF / LF / CR，空白行跳过，末尾换行不产生多余空行；
/// - 首行可作为表头生成对象数组（重复表头追加 `_2`、`_3`，空表头命名为 `column_N`）；
/// - 可选的类型推断：true/false（不区分大小写）、null、合法 JSON 数字，其余保持字符串。
enum CSV2JSONLogic {
    struct Options: Equatable {
        var delimiter: String
        var hasHeader: Bool
        var inferTypes: Bool
        var prettyPrinted: Bool

        init(delimiter: String = ",", hasHeader: Bool = true, inferTypes: Bool = false, prettyPrinted: Bool = true) {
            self.delimiter = delimiter
            self.hasHeader = hasHeader
            self.inferTypes = inferTypes
            self.prettyPrinted = prettyPrinted
        }
    }

    static func convert(_ csv: String, options: Options = Options()) throws -> String {
        let delimiter = try validatedDelimiter(options.delimiter)
        guard !csv.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CSV2JSONError.emptyInput
        }
        let rows = try parse(csv, delimiter: delimiter)
        guard let first = rows.first else { throw CSV2JSONError.emptyInput }

        let result: JSONValue
        if options.hasHeader {
            let headers = uniqueHeaders(first)
            var objects: [JSONValue] = []
            for row in rows.dropFirst() {
                var members: [JSONMember] = []
                for (index, header) in headers.enumerated() {
                    let raw = index < row.count ? row[index] : ""
                    members.append(JSONMember(key: header, value: cellValue(raw, inferTypes: options.inferTypes)))
                }
                objects.append(.object(members))
            }
            result = .array(objects)
        } else {
            let arrays: [JSONValue] = rows.map { row in
                .array(row.map { cellValue($0, inferTypes: options.inferTypes) })
            }
            result = .array(arrays)
        }
        return JSONDocument.serialize(result, indent: options.prettyPrinted ? "  " : nil)
    }

    static func convert(_ csv: String, delimiter: String) throws -> String {
        try convert(csv, options: Options(delimiter: delimiter))
    }

    static func validatedDelimiter(_ delimiter: String) throws -> Character {
        // 限定为单个标量：CRLF 与带组合字符的字母也是单个 Character
        guard delimiter.unicodeScalars.count == 1, let character = delimiter.first,
              character != "\"", character != "\n", character != "\r" else {
            throw CSV2JSONError.invalidDelimiter(delimiter)
        }
        return character
    }

    /// RFC 4180 解析：返回原始字段矩阵。空输入返回空数组。
    /// 内部按 Unicode 标量遍历（避免 Swift 把 CRLF 合并成一个 Character）。
    static func parse(_ csv: String, delimiter: Character = ",") throws -> [[String]] {
        let delimiterScalar = try validatedDelimiter(String(delimiter)).unicodeScalars.first!
        let chars = Array(csv.unicodeScalars)

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var justClosedQuote = false
        var quoteStart = 0
        var rowHasAny = false
        var index = chars.first == "\u{FEFF}" ? 1 : 0

        /// 标量下标换算成错误里使用的 Character 偏移；只在出错时才计算。
        func characterOffset(_ scalarIndex: Int) -> Int {
            var prefix = String.UnicodeScalarView()
            prefix.append(contentsOf: chars[..<scalarIndex])
            return String(prefix).count
        }

        func finishField() {
            row.append(field)
            field = ""
        }

        func finishRow() {
            finishField()
            // 跳过完全空白行（行内没有任何字符或分隔符）；带引号的空字段（""）仍保留
            if !(row.count == 1 && row[0].isEmpty && !rowHasAny) {
                rows.append(row)
            }
            row = []
            rowHasAny = false
        }

        while index < chars.count {
            let c = chars[index]

            if inQuotes {
                if c == "\"" {
                    if index + 1 < chars.count && chars[index + 1] == "\"" {
                        field.unicodeScalars.append("\"")
                        index += 2
                    } else {
                        inQuotes = false
                        justClosedQuote = true
                        index += 1
                    }
                } else {
                    field.unicodeScalars.append(c)
                    index += 1
                }
                continue
            }

            if justClosedQuote {
                if c == delimiterScalar {
                    finishField()
                    rowHasAny = true
                    justClosedQuote = false
                    index += 1
                } else if c == "\r" {
                    if index + 1 < chars.count && chars[index + 1] == "\n" { index += 1 }
                    finishRow()
                    justClosedQuote = false
                    index += 1
                } else if c == "\n" {
                    finishRow()
                    justClosedQuote = false
                    index += 1
                } else {
                    throw CSV2JSONError.unexpectedCharacterAfterQuote(offset: characterOffset(index))
                }
                continue
            }

            if c == "\"" {
                if field.isEmpty {
                    inQuotes = true
                    quoteStart = index
                    rowHasAny = true
                } else {
                    // 非引号字段中间的引号按字面字符处理（宽松模式）
                    field.unicodeScalars.append("\"")
                }
                index += 1
            } else if c == delimiterScalar {
                finishField()
                rowHasAny = true
                index += 1
            } else if c == "\r" {
                if index + 1 < chars.count && chars[index + 1] == "\n" { index += 1 }
                finishRow()
                index += 1
            } else if c == "\n" {
                finishRow()
                index += 1
            } else {
                field.unicodeScalars.append(c)
                rowHasAny = true
                index += 1
            }
        }

        if inQuotes {
            throw CSV2JSONError.unterminatedQuotedField(offset: characterOffset(quoteStart))
        }
        if justClosedQuote || !field.isEmpty || !row.isEmpty || rowHasAny {
            finishRow()
        }
        return rows
    }

    static func uniqueHeaders(_ raw: [String]) -> [String] {
        var used: Set<ExactKey> = []
        /// 每个名称下一个待试的后缀；`used` 只增不减，从上次停下处接着试结果不变。
        var nextSuffix: [ExactKey: Int] = [:]
        var result: [String] = []
        for (index, name) in raw.enumerated() {
            let base = name.isEmpty ? "column_\(index + 1)" : name
            var candidate = base
            if used.contains(ExactKey(base)) {
                var suffix = nextSuffix[ExactKey(base)] ?? 2
                while used.contains(ExactKey("\(base)_\(suffix)")) { suffix += 1 }
                candidate = "\(base)_\(suffix)"
                nextSuffix[ExactKey(base)] = suffix + 1
            }
            used.insert(ExactKey(candidate))
            result.append(candidate)
        }
        return result
    }

    static func cellValue(_ raw: String, inferTypes: Bool) -> JSONValue {
        guard inferTypes else { return .string(raw) }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .string(raw) }
        let lowered = trimmed.lowercased()
        if lowered == "true" { return .bool(true) }
        if lowered == "false" { return .bool(false) }
        if lowered == "null" { return .null }
        if isJSONNumber(trimmed) { return .number(trimmed) }
        return .string(raw)
    }

    /// 严格的 JSON 数字语法：-?(0|[1-9]\d*)(\.\d+)?([eE][+-]?\d+)?（拒绝 007、+1、.5、1. 等）。
    static func isJSONNumber(_ text: String) -> Bool {
        // 按标量比较：Character "1️⃣" 也落在 "0"..."9" 之间
        let chars = Array(text.unicodeScalars)
        guard !chars.isEmpty else { return false }
        var index = 0
        if chars[index] == "-" { index += 1 }
        guard index < chars.count else { return false }
        if chars[index] == "0" {
            index += 1
        } else if chars[index] >= "1" && chars[index] <= "9" {
            index += 1
            while index < chars.count && chars[index] >= "0" && chars[index] <= "9" { index += 1 }
        } else {
            return false
        }
        if index < chars.count && chars[index] == "." {
            index += 1
            let start = index
            while index < chars.count && chars[index] >= "0" && chars[index] <= "9" { index += 1 }
            if index == start { return false }
        }
        if index < chars.count && (chars[index] == "e" || chars[index] == "E") {
            index += 1
            if index < chars.count && (chars[index] == "+" || chars[index] == "-") { index += 1 }
            let start = index
            while index < chars.count && chars[index] >= "0" && chars[index] <= "9" { index += 1 }
            if index == start { return false }
        }
        return index == chars.count
    }
}
