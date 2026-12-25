import Foundation

/// XML 美化 / 压缩逻辑。
/// 美化：按嵌套缩进，属性原样保留，CDATA 内容原样保留，做标签配对校验。
/// 压缩：去掉注释与元素间空白，文本内连续空白折叠为单个空格并去首尾空白。
enum XMLLogic {

    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let tokens = try MarkupTokenizer.tokenize(input, mode: .xml)
        try validate(tokens)
        let unit = options.indent.unit

        var lines: [String] = []
        var depth = 0
        var i = 0

        func indentString(_ level: Int) -> String {
            String(repeating: unit, count: max(0, level))
        }

        while i < tokens.count {
            switch tokens[i] {
            case .openTag(let name, let raw, let selfClosing):
                if selfClosing {
                    lines.append(indentString(depth) + raw)
                    i += 1
                } else if i + 1 < tokens.count, case .closeTag(let closeName, let closeRaw) = tokens[i + 1], closeName == name {
                    lines.append(indentString(depth) + raw + closeRaw)
                    i += 2
                } else if i + 2 < tokens.count,
                          case .text(let textRaw) = tokens[i + 1],
                          case .closeTag(let closeName, let closeRaw) = tokens[i + 2],
                          closeName == name {
                    let text = FormatterText.collapseAndTrim(textRaw)
                    lines.append(indentString(depth) + raw + text + closeRaw)
                    i += 3
                } else {
                    lines.append(indentString(depth) + raw)
                    depth += 1
                    i += 1
                }

            case .closeTag(_, let raw):
                depth = max(0, depth - 1)
                lines.append(indentString(depth) + raw)
                i += 1

            case .text(let raw):
                let collapsed = FormatterText.collapseAndTrim(raw)
                if !collapsed.isEmpty {
                    lines.append(indentString(depth) + collapsed)
                }
                i += 1

            case .comment(let raw), .cdata(let raw), .doctype(let raw), .processingInstruction(let raw):
                lines.append(indentString(depth) + raw)
                i += 1

            case .rawElement(_, let openRaw, let content, let closeRaw):
                // XML 模式下不会产生 rawElement；保留兜底
                lines.append(indentString(depth) + openRaw + content + closeRaw)
                i += 1

            case .erbTag(let raw):
                lines.append(indentString(depth) + raw)
                i += 1
            }
        }

        return lines.joined(separator: "\n")
    }

    static func minify(_ input: String) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let tokens = try MarkupTokenizer.tokenize(input, mode: .xml)
        try validate(tokens)

        var result = ""
        for token in tokens {
            switch token {
            case .comment:
                continue
            case .text(let raw):
                let collapsed = FormatterText.collapseAndTrim(raw)
                if !collapsed.isEmpty {
                    result += collapsed
                }
            case .doctype(let raw), .processingInstruction(let raw), .cdata(let raw):
                result += raw
            case .openTag(_, let raw, _), .closeTag(_, let raw):
                result += raw
            case .rawElement(_, let openRaw, let content, let closeRaw):
                result += openRaw + content + closeRaw
            case .erbTag(let raw):
                result += raw
            }
        }
        return result
    }

    /// 校验标签配对（XML 大小写敏感）。
    private static func validate(_ tokens: [MarkupToken]) throws {
        var stack: [String] = []
        for token in tokens {
            switch token {
            case .openTag(let name, _, let selfClosing):
                if !selfClosing {
                    stack.append(name)
                }
            case .closeTag(let name, _):
                guard let top = stack.popLast() else {
                    throw FormatterError.malformed("多余的结束标签 </\(name)>")
                }
                guard top == name else {
                    throw FormatterError.malformed("标签不匹配：期望 </\(top)>，实际 </\(name)>")
                }
            default:
                break
            }
        }
        if let open = stack.last {
            throw FormatterError.malformed("标签未闭合：<\(open)>")
        }
    }
}
