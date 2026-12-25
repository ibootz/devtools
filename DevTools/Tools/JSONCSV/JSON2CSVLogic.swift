import Foundation

enum JSON2CSVError: LocalizedError, Equatable {
    case invalidDelimiter(String)
    case unsupportedStructure(String)

    var errorDescription: String? {
        switch self {
        case .invalidDelimiter(let delimiter):
            return "无效的分隔符：\(delimiter)（须为单个字符，且不能是引号或换行）"
        case .unsupportedStructure(let message):
            return message
        }
    }
}

/// JSON 数组转 CSV：
/// - 表头取所有对象键的并集（按首次出现顺序），缺失的键输出空单元格；
/// - 字段按 RFC 4180 转义（含分隔符、双引号、回车、换行时整体加双引号，内部双引号写成两个）；
/// - 嵌套的对象/数组以紧凑 JSON 文本写入单元格；
/// - 支持单个对象（当作一行）、数组的数组（无表头逐行输出）。
enum JSON2CSVLogic {
    struct Options: Equatable {
        var delimiter: String
        var includeHeader: Bool
        var lineEnding: String

        init(delimiter: String = ",", includeHeader: Bool = true, lineEnding: String = "\n") {
            self.delimiter = delimiter
            self.includeHeader = includeHeader
            self.lineEnding = lineEnding
        }
    }

    static func convert(_ json: String, options: Options = Options()) throws -> String {
        let delimiter = try validatedDelimiter(options.delimiter)
        let value = try OrderedJSONParser.parse(json)
        let table = try makeTable(from: value)
        var lines: [String] = []
        if options.includeHeader, !table.headers.isEmpty {
            lines.append(encodeRow(table.headers, delimiter: delimiter))
        }
        for row in table.rows {
            lines.append(encodeRow(row, delimiter: delimiter))
        }
        return lines.joined(separator: options.lineEnding)
    }

    static func convert(_ json: String, delimiter: String) throws -> String {
        try convert(json, options: Options(delimiter: delimiter))
    }

    /// 把 JSON 值拆成表头与字符串单元格矩阵。
    static func makeTable(from value: OrderedJSONValue) throws -> (headers: [String], rows: [[String]]) {
        switch value {
        case .object(let members):
            let headers = members.map { $0.key }
            return (headers, [objectValues(value, headers: headers)])
        case .array(let items):
            if items.isEmpty { return ([], []) }
            let allObjects = items.allSatisfy { item in
                if case .object = item { return true }
                return false
            }
            if allObjects {
                var headers: [String] = []
                var seen: Set<String> = []
                for item in items {
                    if case .object(let members) = item {
                        for member in members where !seen.contains(member.key) {
                            seen.insert(member.key)
                            headers.append(member.key)
                        }
                    }
                }
                let rows = items.map { objectValues($0, headers: headers) }
                return (headers, rows)
            }
            let allArrays = items.allSatisfy { item in
                if case .array = item { return true }
                return false
            }
            if allArrays {
                var rows: [[String]] = []
                for item in items {
                    if case .array(let cells) = item {
                        rows.append(cells.map { cellString($0) })
                    }
                }
                return ([], rows)
            }
            throw JSON2CSVError.unsupportedStructure("JSON 数组元素必须全部是对象或全部是数组")
        default:
            throw JSON2CSVError.unsupportedStructure("JSON 顶层必须是由对象组成的数组（或单个对象）")
        }
    }

    static func validatedDelimiter(_ delimiter: String) throws -> Character {
        let chars = Array(delimiter)
        guard chars.count == 1, let character = chars.first else {
            throw JSON2CSVError.invalidDelimiter(delimiter)
        }
        guard character != "\"", character != "\n", character != "\r" else {
            throw JSON2CSVError.invalidDelimiter(delimiter)
        }
        return character
    }

    static func cellString(_ value: OrderedJSONValue) -> String {
        switch value {
        case .null: return ""
        case .bool(let flag): return flag ? "true" : "false"
        case .number(let raw): return raw
        case .string(let text): return text
        case .array, .object:
            return OrderedJSONWriter.serialize(value, pretty: false)
        }
    }

    static func encodeRow(_ fields: [String], delimiter: Character) -> String {
        fields.map { escapeField($0, delimiter: delimiter) }.joined(separator: String(delimiter))
    }

    static func escapeField(_ field: String, delimiter: Character) -> String {
        let needsQuoting = field.contains(delimiter)
            || field.contains("\"")
            || field.contains("\n")
            || field.contains("\r")
        guard needsQuoting else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func objectValues(_ value: OrderedJSONValue, headers: [String]) -> [String] {
        guard case .object(let members) = value else {
            return headers.map { _ in "" }
        }
        var map: [String: OrderedJSONValue] = [:]
        for member in members {
            map[member.key] = member.value
        }
        return headers.map { key in
            guard let cell = map[key] else { return "" }
            return cellString(cell)
        }
    }
}
