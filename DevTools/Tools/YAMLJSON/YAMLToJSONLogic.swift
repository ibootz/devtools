import Foundation

/// YAML 子集 → JSON 的纯逻辑层。
///
/// 支持的 YAML 子集：
/// - 块映射（`key: value`）、块序列（`- item`）、按缩进嵌套；
/// - 行内流式集合 `{}` 与 `[]`（可嵌套，单行）；
/// - 单引号 / 双引号字符串及其转义；
/// - 注释（`#` 前必须有空白或位于行首）；
/// - 块标量 `|`（字面）与 `>`（折叠），支持 `-` / `+` 与显式缩进指示符；
/// - `null` / `~`、`true` / `false`、整数、浮点数、十六进制与八进制数字。
/// 不支持锚点/别名、标签、多文档与多行纯量；遇到超出子集的输入会返回带行列号的错误。
enum YAMLToJSONLogic {

    typealias JSONValue = JSONFormatterLogic.Value
    typealias JSONEntry = JSONFormatterLogic.Entry

    struct ParseError: LocalizedError, Equatable {
        let message: String
        let line: Int
        let column: Int

        var errorDescription: String? {
            "第 \(line) 行第 \(column) 列：\(message)"
        }
    }

    /// 解析 YAML 子集为 JSON 值模型；失败时抛出带行号/列号的 `ParseError`。
    static func parseYAML(_ input: String) throws -> JSONValue {
        var parser = Parser(input)
        return try parser.parseDocument()
    }

    /// 将 YAML 字符串转换为带缩进的 JSON 字符串。
    static func convert(_ yaml: String, indentation: JSONFormatterLogic.IndentStyle = .twoSpaces) throws -> String {
        let value = try parseYAML(yaml)
        var options = JSONFormatterLogic.Options()
        options.indentStyle = indentation
        return JSONFormatterLogic.serialize(value, options: options)
    }

    /// 若字符串会被 YAML 解析为数字，则返回规范化后的合法 JSON 数字字面量；否则返回 nil。
    static func normalizedNumberIfAny(_ text: String) -> String? {
        YAMLJSONSupport.normalizeNumber(text)
    }
}
