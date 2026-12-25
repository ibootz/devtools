import Foundation

/// JSON 转 PHP 数组字面量：
/// - JSON 数组 → PHP 列表字面量（`[...]` 或 `array(...)`）；
/// - JSON 对象 → PHP 关联数组字面量（每个键写成单引号字符串 + `=>`）；
/// - 字符串统一用单引号，反斜杠与单引号按 PHP 单引号字符串规则转义（`\\`、`\'`）；
/// - 空数组与空对象都输出空的 PHP 数组（`[]` / `array()`，PHP 中二者无区别）；
/// - 支持 4 空格缩进美化输出与紧凑输出。
enum JSON2PHPLogic {
    struct Options: Equatable {
        var useShortArray: Bool
        var prettyPrinted: Bool
        var indentUnit: String

        init(useShortArray: Bool = true, prettyPrinted: Bool = true, indentUnit: String = "    ") {
            self.useShortArray = useShortArray
            self.prettyPrinted = prettyPrinted
            self.indentUnit = indentUnit
        }
    }

    static func convert(_ json: String, options: Options = Options()) throws -> String {
        let value = try JSONDocument.parse(json, duplicateKeys: .lastWins)
        return literal(for: value, options: options, level: 0)
    }

    /// 生成单个 JSON 值对应的 PHP 字面量；level 为当前缩进层级。
    static func literal(for value: JSONValue, options: Options = Options(), level: Int = 0) -> String {
        switch value {
        case .null:
            return "null"
        case .bool(let flag):
            return flag ? "true" : "false"
        case .number(let raw):
            return raw
        case .string(let text):
            return singleQuoted(text)
        case .array(let items):
            let entries = items.map { literal(for: $0, options: options, level: level + 1) }
            return container(entries: entries, options: options, level: level)
        case .object(let members):
            let entries = members.map { member in
                singleQuoted(member.key) + " => " + literal(for: member.value, options: options, level: level + 1)
            }
            return container(entries: entries, options: options, level: level)
        }
    }

    /// PHP 单引号字符串：仅 `\` 与 `'` 需要转义，其余字符原样保留。
    static func singleQuoted(_ text: String) -> String {
        var escaped = ""
        for character in text {
            if character == "\\" {
                escaped += "\\\\"
            } else if character == "'" {
                escaped += "\\'"
            } else {
                escaped.append(character)
            }
        }
        return "'" + escaped + "'"
    }

    private static func container(entries: [String], options: Options, level: Int) -> String {
        let open = options.useShortArray ? "[" : "array("
        let close = options.useShortArray ? "]" : ")"
        guard !entries.isEmpty else { return open + close }
        if !options.prettyPrinted {
            return open + entries.joined(separator: ", ") + close
        }
        let innerIndent = String(repeating: options.indentUnit, count: level + 1)
        let outerIndent = String(repeating: options.indentUnit, count: level)
        var output = open + "\n"
        for (offset, entry) in entries.enumerated() {
            output += innerIndent + entry
            output += offset < entries.count - 1 ? ",\n" : "\n"
        }
        output += outerIndent + close
        return output
    }
}
