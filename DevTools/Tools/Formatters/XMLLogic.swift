import Foundation

/// XML 美化 / 压缩逻辑。
/// 美化：按嵌套缩进，属性原样保留，CDATA 内容原样保留，做标签配对校验。
/// 压缩：去掉注释与元素间空白，文本内连续空白折叠为单个空格并去首尾空白。
///
/// 文字与子元素混排时，凭空加减空白会改变文字内容，因此整段保持在一行，只折叠已有空白。
/// `xml:space="preserve"` 的元素逐字保留（XML 1.0 §2.10）。
enum XMLLogic {

    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let document = try XMLDocumentTokens(FormatterText.bytes(input))
        let bytes = document.bytes, tokens = document.tokens
        var out = FormatterOutput(unit: options.indent.unit, capacity: bytes.count * 3 / 2)

        var i = 0
        while i < tokens.count {
            let token = tokens[i]
            if token.kind == .closeTag { out.indent -= 1 }
            if token.kind == .text {
                // 只含子元素的元素里，文字 token 必定是空白；根元素之外的文字单独成行
                let content = FormatterText.trimmed(bytes[token.range])
                if !content.isEmpty {
                    out.newline()
                    out.writeCollapsed(content)
                }
                i += 1
                continue
            }
            out.newline()
            if token.kind == .openTag, document.keepsOnOneLine[i] {
                let close = document.closeIndex[i]
                document.writeInline(i...close, keepsComments: true, to: &out)
                i = close
            } else {
                out.write(bytes[token.range])
                if token.kind == .openTag { out.indent += 1 }
            }
            i += 1
        }
        return out.finish()
    }

    static func minify(_ input: String) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let document = try XMLDocumentTokens(FormatterText.bytes(input))
        let tokens = document.tokens
        var out = FormatterOutput(unit: "", capacity: document.bytes.count)

        var i = 0
        while i < tokens.count {
            switch tokens[i].kind {
            case .text:
                out.writeCollapsed(FormatterText.trimmed(document.bytes[tokens[i].range]))
            case .comment:
                break
            case .openTag where document.keepsOnOneLine[i]:
                document.writeInline(i...document.closeIndex[i], keepsComments: false, to: &out)
                i = document.closeIndex[i]
            default:
                out.write(document.bytes[tokens[i].range])
            }
            i += 1
        }
        return out.finish()
    }
}

/// 已校验配对的 XML token，附带每个元素能否拆行的判断。
private struct XMLDocumentTokens {
    let bytes: [UInt8]
    let tokens: [MarkupToken]
    /// 开始标签对应的结束标签下标，其余位置为 0。
    private(set) var closeIndex: [Int]
    /// 元素为空、直接含有文字或 CDATA，或要求保留空白，整段必须在一行内输出。
    private(set) var keepsOnOneLine: [Bool]

    init(_ bytes: [UInt8]) throws {
        self.bytes = bytes
        tokens = try MarkupTokenizer.tokenize(bytes, mode: .xml)
        closeIndex = [Int](repeating: 0, count: tokens.count)
        keepsOnOneLine = [Bool](repeating: false, count: tokens.count)

        var stack: [Int] = []
        for (index, token) in tokens.enumerated() {
            switch token.kind {
            case .openTag:
                stack.append(index)
                keepsOnOneLine[index] = preservesSpace(token) == true
            case .closeTag:
                guard let open = stack.popLast() else {
                    throw FormatterError.malformed("多余的结束标签 </\(token.name)>")
                }
                guard tokens[open].name == token.name else {
                    throw FormatterError.malformed("标签不匹配：期望 </\(tokens[open].name)>，实际 </\(token.name)>")
                }
                closeIndex[open] = index
                if index == open + 1 || (index == open + 2 && tokens[open + 1].kind == .text) {
                    keepsOnOneLine[open] = true
                }
            case .cdata:
                if let parent = stack.last { keepsOnOneLine[parent] = true }
            case .text:
                if let parent = stack.last, !bytes[token.range].allSatisfy(\.isMarkupSpace) {
                    keepsOnOneLine[parent] = true
                }
            default:
                break
            }
        }
        if let open = stack.last {
            throw FormatterError.malformed("标签未闭合：<\(tokens[open].name)>")
        }
    }

    /// 标签上 `xml:space` 的取值；没有声明时为 nil。
    private func preservesSpace(_ token: MarkupToken) -> Bool? {
        let end = token.range.upperBound
        guard let name = FormatterText.find("xml:space", in: bytes, from: token.range.lowerBound, to: end) else { return nil }
        return FormatterText.find("preserve", in: bytes, from: name, to: end) != nil
    }

    /// 输出一个元素及其全部内容，不增加任何空白。没有子元素时去掉内容首尾的空白。
    func writeInline(_ range: ClosedRange<Int>, keepsComments: Bool, to out: inout FormatterOutput) {
        let hasChildElements = tokens[(range.lowerBound + 1)...range.upperBound].contains {
            $0.kind == .openTag || $0.kind == .selfClosingTag
        }
        var preserves = [false]
        var pendingSpace = false
        var lastWritten = range.lowerBound

        func writePendingSpace(before index: Int) {
            let isEdge = lastWritten == range.lowerBound || index == range.upperBound
            if pendingSpace, hasChildElements || !isEdge { out.ensureSpace() }
            pendingSpace = false
            lastWritten = index
        }

        for index in range {
            let token = tokens[index]
            switch token.kind {
            case .text where preserves.last == true:
                out.write(bytes[token.range])
                lastWritten = index
                continue
            case .text:
                let content = FormatterText.trimmed(bytes[token.range])
                pendingSpace = pendingSpace || content.isEmpty || content.startIndex > token.range.lowerBound
                guard !content.isEmpty else { continue }
                writePendingSpace(before: index)
                out.writeCollapsed(content)
                pendingSpace = content.endIndex < token.range.upperBound
                continue
            case .comment where !keepsComments:
                continue
            case .openTag:
                preserves.append(preservesSpace(token) ?? preserves[preserves.count - 1])
            case .closeTag:
                preserves.removeLast()
            default:
                break
            }
            writePendingSpace(before: index)
            out.write(bytes[token.range])
        }
    }
}
