import Foundation

/// 模板标签（如 `<% %>`）对缩进与压缩的影响。
enum MarkupTagKind {
    /// 块开始：其后内容多缩进一级。
    case opener
    /// 块结束：回退一级缩进。
    case closer
    /// 块内分支（如 `else`）：与块开始对齐。
    case branch
    /// 模板注释：压缩时去掉。
    case comment
    /// 不影响缩进，可随文本内联。
    case neutral
}

/// HTML 与 ERB 共用的美化 / 压缩打印。
/// XML 的配对校验与文本规则不同，不走这里（见 `XMLLogic`）。
enum MarkupPrinter {

    /// - Parameter tagKind: 模板标签分类；没有模板标签的语言用默认值即可。
    static func beautify(
        _ input: String,
        mode: MarkupMode,
        options: FormatterOptions,
        tagKind: (String) -> MarkupTagKind = { _ in .neutral }
    ) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let tokens = try MarkupTokenizer.tokenize(input, mode: mode)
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

            case .openTag(let name, let raw, let selfClosing):
                if selfClosing {
                    lines.append(indentString(depth) + raw)
                } else if let inline = inlineContent(tokens, openIndex: i, name: name, tagKind: tagKind) {
                    lines.append(indentString(depth) + raw + inline.content + inline.closeRaw)
                    i = inline.nextIndex
                    continue
                } else {
                    lines.append(indentString(depth) + raw)
                    depth += 1
                }

            case .closeTag(_, let raw):
                depth = max(0, depth - 1)
                lines.append(indentString(depth) + raw)

            case .rawElement(_, let openRaw, let content, let closeRaw):
                if content.contains("\n") {
                    // 闭标签另起一行，内容末尾自带的一个换行要去掉，否则多出空行
                    let body = content.hasSuffix("\n") ? String(content.dropLast()) : content
                    lines.append(indentString(depth) + openRaw)
                    lines.append(body)
                    lines.append(indentString(depth) + closeRaw)
                } else {
                    lines.append(indentString(depth) + openRaw + content + closeRaw)
                }

            case .text(let raw):
                let collapsed = FormatterText.collapseAndTrim(raw)
                if !collapsed.isEmpty {
                    lines.append(indentString(depth) + collapsed)
                }

            case .erbTag(let raw):
                switch tagKind(raw) {
                case .opener:
                    lines.append(indentString(depth) + raw)
                    depth += 1
                case .closer:
                    depth = max(0, depth - 1)
                    lines.append(indentString(depth) + raw)
                case .branch:
                    lines.append(indentString(depth - 1) + raw)
                case .comment, .neutral:
                    lines.append(indentString(depth) + raw)
                }
            }
            i += 1
        }

        return lines.joined(separator: "\n")
    }

    /// - Parameter tagKind: 模板标签分类；没有模板标签的语言用默认值即可。
    static func minify(
        _ input: String,
        mode: MarkupMode,
        tagKind: (String) -> MarkupTagKind = { _ in .neutral }
    ) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let tokens = try MarkupTokenizer.tokenize(input, mode: mode)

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
                if tagKind(raw) == .comment { continue }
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

    /// 若 `openIndex` 处的开标签直到同名闭标签之间只有文本和不影响缩进的模板标签，返回内联所需信息。
    private static func inlineContent(
        _ tokens: [MarkupToken],
        openIndex: Int,
        name: String,
        tagKind: (String) -> MarkupTagKind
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
