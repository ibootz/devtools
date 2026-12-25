import Foundation

/// HTML 美化 / 压缩逻辑。
/// 美化：标签换行并按嵌套缩进，`pre` / `textarea` / `script` / `style` 内容原样保留。
/// 压缩：去掉注释与元素间空白，文本内连续空白折叠为单个空格。
enum HTMLLogic {

    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let tokens = try MarkupTokenizer.tokenize(input, mode: .html)
        let unit = options.indent.unit

        var lines: [String] = []
        var depth = 0
        var i = 0

        func indentString(_ level: Int) -> String {
            String(repeating: unit, count: max(0, level))
        }

        while i < tokens.count {
            switch tokens[i] {
            case .doctype(let raw), .comment(let raw), .cdata(let raw), .processingInstruction(let raw):
                lines.append(indentString(depth) + raw)
                i += 1

            case .erbTag(let raw):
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
                        var body = content
                        if body.hasSuffix("\n") {
                            body.removeLast()
                        }
                        lines.append(body)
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
            }
        }

        return lines.joined(separator: "\n")
    }

    static func minify(_ input: String) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let tokens = try MarkupTokenizer.tokenize(input, mode: .html)

        var result = ""
        for token in tokens {
            switch token {
            case .doctype(let raw), .cdata(let raw), .processingInstruction(let raw):
                result += raw
            case .comment:
                continue
            case .openTag(_, let raw, _), .closeTag(_, let raw):
                result += raw
            case .rawElement(_, let openRaw, let content, let closeRaw):
                result += openRaw + content + closeRaw
            case .erbTag(let raw):
                result += raw
            case .text(let raw):
                let collapsed = FormatterText.collapseWhitespaceRuns(raw)
                if collapsed.trimmingCharacters(in: .whitespaces).isEmpty { continue }
                result += collapsed
            }
        }
        return result
    }

    // MARK: - 单行内联判断

    /// 若 `openIndex` 处的开标签直到同名闭标签之间只有文本（无子元素），返回内联所需信息。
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
