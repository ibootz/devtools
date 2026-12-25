import Foundation

/// ERB 模板美化 / 压缩逻辑。
/// `<% %>`、`<%= %>`、`<%# %>`（以及 `<%- -%>` 等裁剪写法）整体视为原子 token；
/// Ruby 控制块（`do` / `if` / `end` 等）参与缩进，非控制 ERB 标签可随文本内联。
enum ERBLogic {

    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try MarkupPrinter.beautify(input, mode: .erb, options: options, tagKind: tagKind)
    }

    static func minify(_ input: String) throws -> String {
        try MarkupPrinter.minify(input, mode: .erb, tagKind: tagKind)
    }

    // MARK: - ERB 标签分类

    /// 把 `<% ... %>` 原始文本剥成 Ruby 代码（去掉标记、裁剪符、首尾空白与开头的注释行）。
    /// 只有 `<%#` 是 ERB 注释，返回 `#`；`<%` 换行后的 `#` 是 Ruby 注释，后面还有代码。
    static func strippedCode(_ raw: String) -> String {
        if raw.hasPrefix("<%#") { return "#" }
        var body = raw
        if body.hasPrefix("<%") { body.removeFirst(2) }
        if body.hasSuffix("%>") { body.removeLast(2) }
        body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("-") {
            body.removeFirst()
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if body.hasPrefix("=") {
            body.removeFirst()
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if body.hasSuffix("-") {
            body.removeLast()
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while body.hasPrefix("#") {
            guard let lineBreak = body.firstIndex(where: { $0.isNewline }) else { return "" }
            body = body[lineBreak...].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return body
    }

    static func tagKind(_ raw: String) -> MarkupTagKind {
        guard raw.hasPrefix("<%"), raw.hasSuffix("%>") else { return .neutral }
        let code = strippedCode(raw)
        if code == "#" { return .comment }
        if code.isEmpty { return .neutral }

        let firstWord = leadingIdentifier(code)
        switch firstWord {
        case "end":
            return .closer
        case "else", "elsif", "when", "rescue", "ensure", "in":
            return .branch
        case "if", "unless", "case", "begin", "for", "while", "until", "class", "module", "def":
            // 单行写法（如 `<% if x; end %>`）不改变缩进
            if code.range(of: #"\bend\b"#, options: .regularExpression) != nil {
                return .neutral
            }
            return .opener
        default:
            break
        }
        if code.range(of: #"\bdo(\s*\|[^|]*\|)?\s*(#[^\n{]*)?$"#, options: .regularExpression) != nil {
            return .opener
        }
        return .neutral
    }

    static func leadingIdentifier(_ code: String) -> String {
        var result = ""
        for ch in code {
            if ch.isLetter || ch == "_" {
                result.append(ch)
            } else {
                break
            }
        }
        return result
    }
}
