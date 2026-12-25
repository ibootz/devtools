import Foundation

/// JSON 格式化、校验与压缩的纯逻辑层。
/// 重复键全部保留，数字字面量与键的顺序不变。
enum JSONFormatterLogic {

    // MARK: - 选项与结果类型

    enum IndentStyle: String, CaseIterable, Identifiable {
        case twoSpaces
        case fourSpaces
        case tab

        var id: String { rawValue }

        var title: String {
            switch self {
            case .twoSpaces: return "2 空格"
            case .fourSpaces: return "4 空格"
            case .tab: return "Tab"
            }
        }

        var unit: String {
            switch self {
            case .twoSpaces: return "  "
            case .fourSpaces: return "    "
            case .tab: return "\t"
            }
        }
    }

    struct Options: Equatable {
        var indentStyle: IndentStyle
        var sortKeys: Bool
        var escapeNonASCII: Bool

        init(indentStyle: IndentStyle = .twoSpaces, sortKeys: Bool = false, escapeNonASCII: Bool = false) {
            self.indentStyle = indentStyle
            self.sortKeys = sortKeys
            self.escapeNonASCII = escapeNonASCII
        }
    }

    struct ValidationInfo: Equatable {
        let valueType: String
        let summary: String
    }

    // MARK: - 公开逻辑 API

    /// 美化输出 JSON。
    static func format(_ input: String, options: Options = Options()) throws -> String {
        try rewrite(input, indent: options.indentStyle.unit, options: options)
    }

    /// 压缩输出 JSON（无多余空白）。
    static func minify(_ input: String, options: Options = Options()) throws -> String {
        try rewrite(input, indent: nil, options: options)
    }

    private static func rewrite(_ input: String, indent: String?, options: Options) throws -> String {
        try DeepStack.run {
            JSONDocument.serialize(
                try JSONDocument.parse(input, duplicateKeys: .keepAll),
                indent: indent,
                sortKeys: options.sortKeys,
                escapeNonASCII: options.escapeNonASCII
            )
        }
    }

    /// 校验 JSON 是否合法；合法时返回类型与摘要，非法时抛出 `JSONParseError`。
    static func validate(_ input: String) throws -> ValidationInfo {
        try DeepStack.run { describe(try JSONDocument.parse(input, duplicateKeys: .keepAll)) }
    }

    private static func describe(_ value: JSONValue) -> ValidationInfo {
        switch value {
        case .object(let members):
            return ValidationInfo(valueType: "Object", summary: "有效的 JSON：对象（\(members.count) 个键）")
        case .array(let items):
            return ValidationInfo(valueType: "Array", summary: "有效的 JSON：数组（\(items.count) 个元素）")
        case .string:
            return ValidationInfo(valueType: "String", summary: "有效的 JSON：字符串")
        case .number:
            return ValidationInfo(valueType: "Number", summary: "有效的 JSON：数字")
        case .bool:
            return ValidationInfo(valueType: "Boolean", summary: "有效的 JSON：布尔值")
        case .null:
            return ValidationInfo(valueType: "Null", summary: "有效的 JSON：null")
        }
    }
}
