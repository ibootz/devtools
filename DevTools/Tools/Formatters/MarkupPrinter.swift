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
///
/// 行内元素、文字之间有没有空白会影响显示，只有挨着块级边界的空白才能随意增删；
/// 其余位置源码有空白就保留（换行或空格），没有就紧挨着输出。
enum MarkupPrinter {

    /// - Parameter tagKind: 模板标签分类；没有模板标签的语言用默认值即可。
    static func beautify(
        _ input: String,
        mode: MarkupMode,
        options: FormatterOptions,
        tagKind: (String) -> MarkupTagKind = { _ in .neutral }
    ) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let flow = MarkupFlow(bytes: FormatterText.bytes(input), mode: mode)
        let bytes = flow.bytes
        let pieces = try flow.pieces(tagKind: tagKind)
        var out = FormatterOutput(unit: options.indent.unit, capacity: bytes.count * 3 / 2)
        var depth = 0
        var i = 0

        /// 在第 `index` 段之前换行；不允许换行的位置则紧挨着输出。
        func startPiece(_ index: Int, level: Int) {
            let piece = pieces[index]
            if piece.needsSameSpace, piece.newlineIsTrimmed, piece.hasNewlineBefore, !piece.isSafeBefore {
                out.write(MarkupFlow.untrimmedNewline)
                return
            }
            if piece.isSafeBefore || piece.hasSpaceBefore {
                if !piece.isSafeBefore, piece.newlineIsTrimmed && level <= 0 || piece.needsSameSpace && !piece.hasNewlineBefore {
                    out.ensureSpace()
                    return
                }
                out.newline()
                out.indent = level
            }
        }

        while i < pieces.count {
            let piece = pieces[i]
            switch piece.token.kind {
            case .openTag:
                startPiece(i, level: depth)
                out.write(bytes[piece.token.range])
                if let close = flow.inlineClose(of: i, in: pieces) {
                    for j in (i + 1)...close {
                        if pieces[j].hasSpaceBefore, !pieces[j].isSafeBefore { out.ensureSpace() }
                        flow.writeInline(pieces[j], to: &out)
                    }
                    i = close
                } else {
                    depth += 1
                }

            case .closeTag:
                // 空元素没有结束标签，`</br>` 不对应任何一级缩进
                if !MarkupTokenizer.voidElements.contains(piece.token.name) { depth = max(0, depth - 1) }
                startPiece(i, level: depth)
                out.write(bytes[piece.token.range])

            case .rawElement:
                startPiece(i, level: depth)
                writeRawElement(piece.token, bytes, level: depth, to: &out)

            case .template:
                switch piece.templateKind {
                case .opener:
                    startPiece(i, level: depth)
                    depth += 1
                case .closer:
                    depth = max(0, depth - 1)
                    startPiece(i, level: depth)
                case .branch:
                    startPiece(i, level: depth - 1)
                case .comment, .neutral:
                    startPiece(i, level: depth)
                }
                out.write(bytes[piece.token.range])

            case .text:
                startPiece(i, level: depth)
                flow.writeInline(piece, to: &out)

            case .selfClosingTag, .comment, .cdata, .declaration, .processingInstruction:
                startPiece(i, level: depth)
                out.write(bytes[piece.token.range])
            }
            i += 1
        }
        return out.finish()
    }

    /// - Parameter tagKind: 模板标签分类；没有模板标签的语言用默认值即可。
    static func minify(
        _ input: String,
        mode: MarkupMode,
        tagKind: (String) -> MarkupTagKind = { _ in .neutral }
    ) throws -> String {
        try FormatterText.requireNonEmpty(input)
        let flow = MarkupFlow(bytes: FormatterText.bytes(input), mode: mode)
        var out = FormatterOutput(unit: "", capacity: flow.bytes.count)
        var pendingSpace = false
        var pendingNewline = false
        var isAfterTrim = false
        for piece in try flow.pieces(tagKind: tagKind) {
            pendingSpace = pendingSpace || (piece.hasSpaceBefore && !(piece.isSafeBefore && piece.followsMarkup))
            pendingNewline = pendingNewline || piece.hasNewlineBefore
            if piece.token.kind == .comment || piece.templateKind == .comment {
                pendingNewline = pendingNewline || pendingSpace || piece.token.kind == .comment
                continue
            }
            if pendingSpace {
                if !piece.needsSameSpace || !pendingNewline {
                    out.ensureSpace()
                } else if isAfterTrim {
                    out.write(MarkupFlow.untrimmedNewline)
                } else {
                    out.newline()
                }
            }
            pendingSpace = false
            pendingNewline = false
            isAfterTrim = piece.token.kind == .template && flow.bytes[piece.token.range].suffix(3).first == UInt8(ascii: "-")
            flow.writeInline(piece, to: &out)
        }
        return out.finish()
    }

    /// `script`、`style` 首尾的空白没有含义，多行时标签各占一行；`title` 是普通文字；其余元素逐字保留。
    private static func writeRawElement(_ token: MarkupToken, _ bytes: [UInt8], level: Int, to out: inout FormatterOutput) {
        let open = bytes[token.range.lowerBound..<token.content.lowerBound]
        let close = bytes[token.content.upperBound..<token.range.upperBound]
        var content = bytes[token.content]
        switch token.name {
        case "title":
            out.write(open)
            out.writeCollapsed(FormatterText.trimmed(content))
            out.write(close)
        case "script", "style":
            guard content.contains(0x0A) else { fallthrough }
            out.write(open)
            if content.first(where: { $0 != 0x20 && $0 != 0x09 && $0 != 0x0D }) != 0x0A {
                out.newline()
                out.indent = 0
            }
            while let last = content.last, last == 0x20 || last == 0x09 { content.removeLast() }
            out.write(content)
            out.newline()
            out.indent = level
            out.write(close)
        default:
            out.write(bytes[token.range])
        }
    }
}

/// 把 token 序列整理成可直接打印的片段，并算出相邻片段之间的空白是否影响显示。
private struct MarkupFlow {

    struct Piece {
        let token: MarkupToken
        let templateKind: MarkupTagKind
        /// 与前一段之间原有空白。
        let hasSpaceBefore: Bool
        /// 与前一段之间原有换行。
        let hasNewlineBefore: Bool
        /// 与前一段之间的空白可以随意增删。
        var isSafeBefore = false
        /// 前后两段都不是文字。
        var followsMarkup = false
        /// 前一段是 `-%>`，紧跟其后的换行不会输出。
        let newlineIsTrimmed: Bool
        /// `<%-` 会吃掉行首缩进，部分 ERB 实现还会吃掉它与前一个标签之间的空格，因此空格与换行不能互换。
        let needsSameSpace: Bool
    }

    let bytes: [UInt8]
    let mode: MarkupMode

    /// 标准库 ERB 只吃掉紧跟在 `-%>` 后的换行，隔着空格的会输出。
    static let untrimmedNewline = Array(" \n".utf8)[...]

    // MARK: - 空白的作用

    /// 本身占据行内位置的空元素；其余空元素不显示，或是块级。
    private static let replacedElements: Set<String> = ["embed", "iframe", "img", "input", "textarea", "wbr"]

    fileprivate enum Edge {
        /// 边界外侧的空白不显示。
        case boundary
        /// 边界外侧的空白会显示。
        case content
        /// 不影响判断，继续看再外侧的内容。
        case transparent
    }

    /// `leading` 为 true 时看这一段的左侧，否则看右侧。
    private func edge(of piece: Piece, leading: Bool) -> Edge {
        let name = piece.token.name
        switch piece.token.kind {
        case .declaration:
            return .boundary
        case .comment, .processingInstruction:
            return .transparent
        case .text, .cdata:
            return .content
        case .template:
            switch piece.templateKind {
            case .comment: return .transparent
            case .opener: return leading ? .content : innerEdge(ofBlock: piece.token)
            case .closer, .branch, .neutral: return .content
            }
        case .openTag, .closeTag, .selfClosingTag, .rawElement:
            if MarkupTokenizer.blockElements.contains(name) { return .boundary }
            if MarkupFlow.replacedElements.contains(name) { return .content }
            if MarkupTokenizer.inlineBlockElements.contains(name) {
                if piece.token.kind == .selfClosingTag { return .content }
                return leading == (piece.token.kind == .openTag) ? .content : .boundary
            }
            // 自定义组件写成自闭合时，不知道会显示什么
            if piece.token.kind == .selfClosingTag, !MarkupTokenizer.voidElements.contains(name) { return .content }
            return .transparent
        }
    }

    /// 块开始标签的内侧。内容最多输出一次的块不影响判断；循环体首尾相接，开头的空白会出现在两次循环之间。
    private func innerEdge(ofBlock token: MarkupToken) -> Edge {
        let code = ERBLogic.strippedCode(String(decoding: bytes[token.range], as: UTF8.self))
        switch ERBLogic.leadingIdentifier(code) {
        case "if", "unless", "begin": return .transparent
        // `case` 与第一个 `when` 之间的空白不会输出
        case "case": return .boundary
        default: return .content
        }
    }

    // MARK: - 切分

    func pieces(tagKind: (String) -> MarkupTagKind) throws -> [Piece] {
        var pieces: [Piece] = []
        var hasSpace = false
        var hasNewline = false
        var newlineIsTrimmed = false
        var hasUntrimmedNewline = false

        func append(_ token: MarkupToken, kind: MarkupTagKind = .neutral) {
            let needsSameSpace = token.kind == .template && bytes[token.range].starts(with: "<%-".utf8)
            if needsSameSpace, hasUntrimmedNewline {
                hasSpace = true
                hasNewline = true
            }
            pieces.append(Piece(
                token: token, templateKind: kind, hasSpaceBefore: hasSpace, hasNewlineBefore: hasNewline,
                newlineIsTrimmed: newlineIsTrimmed,
                needsSameSpace: needsSameSpace))
            hasUntrimmedNewline = false
            hasSpace = false
            hasNewline = false
            newlineIsTrimmed = false
        }

        for token in try MarkupTokenizer.tokenize(bytes, mode: mode) {
            switch token.kind {
            case .text:
                var range = token.range
                if newlineIsTrimmed {
                    let rest = afterTrimmedNewline(range)
                    hasUntrimmedNewline = rest != range && (bytes[range.lowerBound] == 0x20 || bytes[range.lowerBound] == 0x09)
                    range = rest
                }
                let content = FormatterText.trimmed(bytes[range])
                hasSpace = content.startIndex > range.lowerBound || (content.isEmpty && !range.isEmpty)
                hasNewline = bytes[range.lowerBound..<(content.isEmpty ? range.upperBound : content.startIndex)].contains(0x0A)
                guard !content.isEmpty else { continue }
                hasUntrimmedNewline = false
                append(MarkupToken(kind: .text, range: content.startIndex..<content.endIndex))
                hasSpace = content.endIndex < range.upperBound
                hasNewline = bytes[content.endIndex..<range.upperBound].contains(0x0A)
            case .template:
                append(token, kind: tagKind(String(decoding: bytes[token.range], as: UTF8.self)))
                newlineIsTrimmed = bytes[token.range].suffix(3).first == UInt8(ascii: "-")
            default:
                append(token)
            }
        }

        var isSafe = true
        for index in pieces.indices {
            pieces[index].isSafeBefore = isSafe
            pieces[index].followsMarkup = index == 0
                || (pieces[index].token.kind != .text && pieces[index - 1].token.kind != .text)
            isSafe = edge(of: pieces[index], leading: false).resolved(outer: isSafe)
        }
        isSafe = true
        for index in pieces.indices.reversed() {
            isSafe = edge(of: pieces[index], leading: true).resolved(outer: isSafe)
            pieces[index].isSafeBefore = pieces[index].isSafeBefore || isSafe
        }
        return pieces
    }

    /// 跳过会被 `-%>` 吃掉的行尾换行。
    private func afterTrimmedNewline(_ range: Range<Int>) -> Range<Int> {
        var i = range.lowerBound
        while i < range.upperBound, bytes[i] == 0x20 || bytes[i] == 0x09 || bytes[i] == 0x0D { i += 1 }
        return i < range.upperBound && bytes[i] == 0x0A ? (i + 1)..<range.upperBound : range
    }

    // MARK: - 单行内联

    /// 若第 `open` 段的开标签直到同名闭标签之间只有文字和不影响缩进的模板标签，返回闭标签的下标。
    func inlineClose(of open: Int, in pieces: [Piece]) -> Int? {
        var i = open + 1
        while i < pieces.count {
            switch pieces[i].token.kind {
            case .text:
                break
            case .template where pieces[i].templateKind == .neutral || pieces[i].templateKind == .comment:
                if pieces[i].needsSameSpace, pieces[i].hasNewlineBefore { return nil }
            case .closeTag:
                return pieces[i].token.name == pieces[open].token.name ? i : nil
            default:
                return nil
            }
            i += 1
        }
        return nil
    }

    func writeInline(_ piece: Piece, to out: inout FormatterOutput) {
        if piece.token.kind == .text {
            out.writeCollapsed(bytes[piece.token.range])
        } else {
            out.write(bytes[piece.token.range])
        }
    }
}

private extension MarkupFlow.Edge {
    func resolved(outer: Bool) -> Bool {
        switch self {
        case .boundary: return true
        case .content: return false
        case .transparent: return outer
        }
    }
}
