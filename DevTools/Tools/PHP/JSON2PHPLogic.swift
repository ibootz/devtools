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
        try DeepStack.run {
            literal(for: try JSONDocument.parse(json, duplicateKeys: .lastWins), options: options)
        }
    }

    /// 生成单个 JSON 值对应的 PHP 字面量；level 为当前缩进层级。
    static func literal(for value: JSONValue, options: Options = Options(), level: Int = 0) -> String {
        DeepStack.run {
            var output = ""
            append(value, to: &output, options: options, level: level)
            return output
        }
    }

    /// PHP 单引号字符串：仅 `\` 与 `'` 需要转义，其余字符原样保留。
    static func singleQuoted(_ text: String) -> String {
        var output = ""
        appendSingleQuoted(text, to: &output)
        return output
    }

    private static func append(_ value: JSONValue, to output: inout String, options: Options, level: Int) {
        switch value {
        case .null:
            output += "null"
        case .bool(let flag):
            output += flag ? "true" : "false"
        case .number(let raw):
            // PHP 先读数字再取负，9223372036854775808 已超出整数范围，直接写会变成浮点数；var_export 也这样写。
            output += raw == "-9223372036854775808" ? "-9223372036854775807-1" : raw
        case .string(let text):
            appendSingleQuoted(text, to: &output)
        case .array(let items):
            appendContainer(items, to: &output, options: options, level: level) { item, output in
                append(item, to: &output, options: options, level: level + 1)
            }
        case .object(let members):
            appendContainer(members, to: &output, options: options, level: level) { member, output in
                appendSingleQuoted(member.key, to: &output)
                output += " => "
                append(member.value, to: &output, options: options, level: level + 1)
            }
        }
    }

    /// 按标量遍历：按 Character 遍历时，引号会与其后的组合字符并成一个字符而漏转义。
    private static func appendSingleQuoted(_ text: String, to output: inout String) {
        output += "'"
        for scalar in text.unicodeScalars {
            if scalar == "\\" || scalar == "'" { output += "\\" }
            output.unicodeScalars.append(scalar)
        }
        output += "'"
    }

    private static func appendContainer<Element>(
        _ elements: [Element],
        to output: inout String,
        options: Options,
        level: Int,
        appendElement: (Element, inout String) -> Void
    ) {
        output += options.useShortArray ? "[" : "array("
        for (offset, element) in elements.enumerated() {
            if offset > 0 { output += options.prettyPrinted ? "," : ", " }
            appendLineBreak(to: &output, options: options, level: level + 1)
            appendElement(element, &output)
        }
        if !elements.isEmpty { appendLineBreak(to: &output, options: options, level: level) }
        output += options.useShortArray ? "]" : ")"
    }

    private static func appendLineBreak(to output: inout String, options: Options, level: Int) {
        guard options.prettyPrinted else { return }
        output += "\n"
        for _ in 0..<level { output += options.indentUnit }
    }
}
