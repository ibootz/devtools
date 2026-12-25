import Foundation

/// ERB 模板美化 / 压缩逻辑。
/// `<% %>`、`<%= %>`、`<%# %>`（以及 `<%- -%>` 等裁剪写法）整体视为原子 token；
/// Ruby 控制块（`do` / `if` / `end` 等）参与缩进，非控制 ERB 标签可随文本内联。
enum ERBLogic {

    enum TagKind {
        case opener
        case closer
        case branch
        case comment
        case neutral
    }

    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let tokens = try MarkupTokenizer.tokenize(input, mode: .erb)
        let unit = options.indent.unit

        var lines: [String] = []
        var depth = 0
        var i = 0
        let unitString = unit

        func indentString(_ level: Int) -> String {
            String(repeating: unitString, count: max(0, level))
        }

        while i < tokens.count {
            switch tokens[i] {
            case .doctype(let raw), .comment(let raw), .cdata(let raw), .processingInstruction(let raw):
                lines.append(indentString(depth) + raw)
                i += 1

            case .openTag(let name, let raw, let selfClosing):
                if selfClosing {
                    lines.append(indentString(depth) + raw)
                    i += 1
                } else if let inline = inlineContent(tokens, openIndex: i, name: name) {
                    lines.append(indentString(depth) + raw + inline.content + inline.closeRaw)
                    i = inline.nextIndex
                } else {
                    lines.append(indentString(depth) + raw)
                    depth += 1
                    i += 1
                }

            case .closeTag(_, let raw):
                depth = max(0, depth - 1)
                lines.append(indentString(depth) + raw)
                i += 1

            case .rawElement(_, let openRaw, let content, let closeRaw):
                if content.contains("\n") {
                    lines.append(indentString(depth) + openRaw)
                    if !content.isEmpty {
                        lines.append(content)
                    }
                    lines.append(indentString(depth) + closeRaw)
                } else {
                    lines.append(indentString(depth) + openRaw + content + closeRaw)
                }
                i += 1

            case .text(let raw):
                let collapsed = FormatterText.collapseAndTrim(raw)
                if !collapsed.isEmpty {
                    lines.append(indentString(depth) + collapsed)
                }
                i += 1

            case .erbTag(let raw):
                switch tagKind(raw) {
                case .opener:
                    lines.append(indentString(depth) + raw)
                    depth += 1
                case .closer:
                    depth = max(0, depth - 1)
                    lines.append(indentString(depth) + raw)
                case .branch:
                    let lineDepth = max(0, depth - 1)
                    lines.append(indentString(lineDepth) + raw)
                case .comment, .neutral:
                    lines.append(indentString(depth) + raw)
                }
                i += 1
            }
        }

        return lines.joined(separator: "\n")
    }

    static func minify(_ input: String) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let tokens = try MarkupTokenizer.tokenize(input, mode: .erb)

        var result = ""
        for token in tokens {
            switch token {
            case .doctype(let raw), .cdata(let raw), .processingInstruction(let raw):
                result += raw
            case .comment:
                continue
            case .erbTag(let raw):
                if tagKind(raw) == .comment { continue }
                result += raw
            case .openTag(_, let raw, _), .closeTag(_, let raw):
                result += raw
            case .rawElement(_, let openRaw, let content, let closeRaw):
                result += openRaw + content + closeRaw
            case .text(let raw):
                let collapsed = FormatterText.collapseWhitespaceRuns(raw)
                if collapsed.trimmingCharacters(in: .whitespaces).isEmpty { continue }
                result += collapsed
            }
        }
        return result
    }

    // MARK: - ERB 标签分类

    /// 把 `<% ... %>` 原始文本剥成 Ruby 代码（去掉标记、裁剪符、首尾空白）。
    static func strippedCode(_ raw: String) -> String {
        var body = raw
        if body.hasPrefix("<%") { body.removeFirst(2) }
        if body.hasSuffix("%>") { body.removeLast(2) }
        body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("#") { return "#" }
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
        return body
    }

    static func tagKind(_ raw: String) -> TagKind {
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
        if code.range(of: #"\bdo(\s*\|[^|]*\|)?\s*$"#, options: .regularExpression) != nil {
            return .opener
        }
        return .neutral
    }

    private static func leadingIdentifier(_ code: String) -> String {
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

    // MARK: - 单行内联判断

    private static func inlineContent(
        _ tokens: [MarkupToken],
        openIndex: Int,
        name: String
    ) -> (content: String, closeRaw: String, nextIndex: Int)? {
        var j = openIndex + 1
        var inner = ""
        while j < tokens.count {
            switch tokens[j] {
            case .text(let raw):
                inner += FormatterText.collapseWhitespaceRuns(raw)
                j += 1
            case .erbTag(let raw):
                let kind = tagKind(raw)
                guard kind == .neutral || kind == .comment else { return nil }
                inner += raw
                j += 1
            case .closeTag(let closeName, let raw):
                guard closeName == name else { return nil }
                let trimmed = inner.trimmingCharacters(in: .whitespaces)
                return (trimmed, raw, j + 1)
            default:
                return nil
            }
        }
        return nil
    }
}
