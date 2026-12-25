import Foundation

/// Markdown 解析共用的字符判断与转义。
enum MarkdownText {
    /// 可以用反斜杠转义的字符：全部 ASCII 标点。
    static func isPunctuation(_ byte: UInt8) -> Bool {
        (byte >= 0x21 && byte <= 0x2F) || (byte >= 0x3A && byte <= 0x40) || (byte >= 0x5B && byte <= 0x60)
            || (byte >= 0x7B && byte <= 0x7E)
    }

    static func isSpaceOrTab(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 }

    static func appendEscaped(_ byte: UInt8, to out: inout [UInt8]) {
        switch byte {
        case UInt8(ascii: "&"): out.append(contentsOf: "&amp;".utf8)
        case UInt8(ascii: "<"): out.append(contentsOf: "&lt;".utf8)
        case UInt8(ascii: ">"): out.append(contentsOf: "&gt;".utf8)
        default: out.append(byte)
        }
    }

    /// `start` 处的 `&` 开始的实体长度（含 `&` 与 `;`），不是实体则返回 nil。
    static func entityLength(_ source: [UInt8], at start: Int) -> Int? {
        var end = start + 1
        guard end < source.count else { return nil }
        let isNumeric = source[end] == UInt8(ascii: "#")
        if isNumeric { end += 1 }
        let isHex = isNumeric && end < source.count && source[end] | 0x20 == UInt8(ascii: "x")
        if isHex { end += 1 }
        let bodyStart = end
        while end < source.count, end - bodyStart < 32 {
            let byte = source[end]
            let isHexLetter = byte | 0x20 >= UInt8(ascii: "a") && byte | 0x20 <= UInt8(ascii: "f")
            guard byte.isASCIIDigit || (isNumeric ? isHex && isHexLetter : byte.isASCIILetter) else { break }
            end += 1
        }
        guard end > bodyStart, end < source.count, source[end] == UInt8(ascii: ";"),
              isNumeric ? end - bodyStart <= (isHex ? 6 : 7) : source[bodyStart].isASCIILetter else { return nil }
        return end + 1 - start
    }

    /// 还原反斜杠转义与实体，用于链接地址、标题与代码块语言。
    static func unescaped(_ slice: ArraySlice<UInt8>) -> [UInt8] {
        guard slice.contains(where: { $0 == UInt8(ascii: "\\") || $0 == UInt8(ascii: "&") }) else { return Array(slice) }
        let source = Array(slice)
        var out: [UInt8] = []
        out.reserveCapacity(source.count)
        var index = 0
        while index < source.count {
            if source[index] == UInt8(ascii: "\\"), index + 1 < source.count, isPunctuation(source[index + 1]) {
                out.append(source[index + 1])
                index += 2
            } else if source[index] == UInt8(ascii: "&"), let length = entityLength(source, at: index) {
                let entity = String(decoding: source[index..<(index + length)], as: UTF8.self)
                out.append(contentsOf: HTMLEncodeLogic.decode(entity).utf8)
                index += length
            } else {
                out.append(source[index])
                index += 1
            }
        }
        return out
    }
}

struct MarkdownReference {
    var url: [UInt8]
    var title: [UInt8]?
}

struct MarkdownBlock {
    struct ListInfo {
        var isOrdered: Bool
        /// 无序列表的符号，或有序列表序号后的 `.` `)`。换了符号就是另一个列表。
        var delimiter: UInt8
        var start: Int
        var markerOffset: Int
        var padding: Int
    }

    enum Kind {
        case document, quote, item, paragraph, thematicBreak
        case list(ListInfo)
        case heading(level: Int)
        /// `fence` 为空时是缩进代码块。
        case code(fence: Fence?)
    }

    struct Fence {
        var character: UInt8
        var length: Int
        var indent: Int
    }

    var kind: Kind
    var parent: Int
    var startLine: Int
    var endLine: Int
    var isOpen = true
    var isTight = true
    var firstChild = -1
    var lastChild = -1
    var next = -1
    /// 段落与标题的行内源码，或代码块的文本。
    var content: [UInt8] = []
    /// 列表项的标记信息，与所在列表相同。
    var marker: ListInfo?
    /// 只含链接引用定义的段落不输出。
    var isHidden = false

    var isParagraph: Bool { if case .paragraph = kind { return true } else { return false } }
    var isCode: Bool { if case .code = kind { return true } else { return false } }
    var list: ListInfo? { if case .list(let info) = kind { return info } else { return nil } }

    var isContainer: Bool {
        switch kind {
        case .document, .quote, .item, .list: return true
        case .paragraph, .thematicBreak, .heading, .code: return false
        }
    }
}

/// 块级解析，算法取自 CommonMark 规范附录「A parsing strategy」。逐行推进，不递归。
struct MarkdownBlockParser {
    private(set) var blocks: [MarkdownBlock] = [MarkdownBlock(kind: .document, parent: -1, startLine: 1, endLine: 1)]
    private(set) var references: [String: MarkdownReference] = [:]

    /// 引用与列表的嵌套上限。每行都要逐层核对，不设上限时层数与行数相乘；浏览器本身也只保留 512 层。
    private static let maxDepth = 100

    private let source: [UInt8]
    private var lineStart = 0
    private var lineEnd = 0
    private var lineNumber = 0
    private var tip = 0
    private var oldTip = 0
    private var lastMatched = 0
    private var allClosed = true
    private var openDepth = 0

    private var offset = 0
    private var column = 0
    private var nextNonspace = 0
    private var nextNonspaceColumn = 0
    private var indent = 0
    private var isBlank = false
    private var isInsideTab = false

    init(_ source: [UInt8]) {
        self.source = source
    }

    mutating func parse() {
        var position = 0
        while position < source.count {
            lineStart = position
            while position < source.count, !source[position].isLineBreak { position += 1 }
            lineEnd = position
            if position < source.count {
                let isCRLF = source[position] == 0x0D && position + 1 < source.count && source[position + 1] == 0x0A
                position += isCRLF ? 2 : 1
            }
            lineNumber += 1
            incorporateLine()
        }
        while tip != -1 { finalize(tip, endLine: lineNumber) }
    }

    // MARK: 行内位置

    private func peek(_ position: Int) -> UInt8? { position < lineEnd ? source[position] : nil }

    private func isSpaceOrTab(at position: Int) -> Bool { peek(position).map(MarkdownText.isSpaceOrTab) ?? false }

    private mutating func findNextNonspace() {
        var position = offset
        var columns = column
        while position < lineEnd {
            if source[position] == 0x20 {
                columns += 1
            } else if source[position] == 0x09 {
                columns += 4 - columns % 4
            } else {
                break
            }
            position += 1
        }
        isBlank = position == lineEnd
        nextNonspace = position
        nextNonspaceColumn = columns
        indent = columns - column
    }

    private mutating func advanceToNonspace() {
        offset = nextNonspace
        column = nextNonspaceColumn
        isInsideTab = false
    }

    /// 前移 `count` 个字符；`byColumns` 时按列计，Tab 可以只消耗一部分。
    private mutating func advance(_ count: Int, byColumns: Bool = false) {
        var remaining = count
        while remaining > 0, let byte = peek(offset) {
            guard byte == 0x09 else {
                isInsideTab = false
                offset += 1
                column += 1
                remaining -= 1
                continue
            }
            let toTabStop = 4 - column % 4
            if byColumns {
                isInsideTab = toTabStop > remaining
                let step = min(remaining, toTabStop)
                column += step
                if !isInsideTab { offset += 1 }
                remaining -= step
            } else {
                isInsideTab = false
                column += toTabStop
                offset += 1
                remaining -= 1
            }
        }
    }

    // MARK: 块的开闭

    private mutating func finalize(_ index: Int, endLine: Int) {
        blocks[index].isOpen = false
        blocks[index].endLine = endLine
        if blocks[index].isContainer { openDepth -= 1 }
        switch blocks[index].kind {
        case .paragraph:
            extractReferences(index)
        case .code(let fence):
            if fence == nil { trimIndentedCode(index) }
        case .item:
            if blocks[index].lastChild != -1 {
                blocks[index].endLine = blocks[blocks[index].lastChild].endLine
            } else {
                blocks[index].endLine = blocks[index].startLine
            }
        case .list:
            blocks[index].isTight = isTight(index)
            blocks[index].endLine = blocks[blocks[index].lastChild].endLine
        case .document, .quote, .heading, .thematicBreak:
            break
        }
        tip = blocks[index].parent
    }

    /// 列表项之间、或列表项的直接子块之间有空行，则为松散列表。
    private func isTight(_ list: Int) -> Bool {
        var item = blocks[list].firstChild
        while item != -1 {
            if blocks[item].next != -1, blocks[blocks[item].next].startLine > blocks[item].endLine + 1 { return false }
            var child = blocks[item].firstChild
            while child != -1 {
                if blocks[child].next != -1, blocks[blocks[child].next].startLine > blocks[child].endLine + 1 { return false }
                child = blocks[child].next
            }
            item = blocks[item].next
        }
        return true
    }

    /// 缩进代码块末尾的空行不属于内容。
    private mutating func trimIndentedCode(_ index: Int) {
        var end = blocks[index].content.count
        var position = end
        while position > 0, blocks[index].content[position - 1] == 0x0A || MarkdownText.isSpaceOrTab(blocks[index].content[position - 1]) {
            position -= 1
            if blocks[index].content[position] == 0x0A { end = position }
        }
        let removed = blocks[index].content[end...].reduce(0) { $0 + ($1 == 0x0A ? 1 : 0) }
        blocks[index].content.removeSubrange(end...)
        if removed > 0 { blocks[index].endLine -= removed - 1 }
    }

    private mutating func closeUnmatched() {
        guard !allClosed else { return }
        while oldTip != lastMatched {
            let parent = blocks[oldTip].parent
            finalize(oldTip, endLine: lineNumber - 1)
            oldTip = parent
        }
        allClosed = true
    }

    private mutating func addChild(_ kind: MarkdownBlock.Kind) -> Int {
        let isItem: Bool
        if case .item = kind { isItem = true } else { isItem = false }
        while !blocks[tip].isContainer || (blocks[tip].list != nil) != isItem { finalize(tip, endLine: lineNumber - 1) }

        let index = blocks.count
        blocks.append(MarkdownBlock(kind: kind, parent: tip, startLine: lineNumber, endLine: lineNumber))
        if blocks[tip].lastChild == -1 {
            blocks[tip].firstChild = index
        } else {
            blocks[blocks[tip].lastChild].next = index
        }
        blocks[tip].lastChild = index
        tip = index
        if blocks[index].isContainer { openDepth += 1 }
        return index
    }

    private mutating func addLine() {
        if isInsideTab {
            offset += 1
            blocks[tip].content.append(contentsOf: repeatElement(0x20, count: 4 - column % 4))
        }
        blocks[tip].content.append(contentsOf: source[min(offset, lineEnd)..<lineEnd])
        blocks[tip].content.append(0x0A)
    }

    // MARK: 逐行处理

    private enum Match { case matched, failed, consumedLine }

    private mutating func incorporateLine() {
        offset = lineStart
        column = 0
        isBlank = false
        isInsideTab = false
        oldTip = tip

        var container = 0
        while blocks[container].lastChild != -1, blocks[blocks[container].lastChild].isOpen {
            let child = blocks[container].lastChild
            findNextNonspace()
            let match = continueBlock(child)
            if match == .consumedLine { return }
            if match == .failed { break }
            container = child
        }
        allClosed = container == oldTip
        lastMatched = container

        var isLeaf = blocks[container].isCode
        while !isLeaf {
            findNextNonspace()
            guard let started = startBlock(in: container) else {
                advanceToNonspace()
                break
            }
            container = tip
            isLeaf = started == .leaf
        }

        if !allClosed, !isBlank, blocks[tip].isParagraph {
            addLine()
            return
        }
        closeUnmatched()
        switch blocks[container].kind {
        case .paragraph, .code:
            addLine()
        case .heading, .thematicBreak:
            break
        case .document, .quote, .item, .list:
            guard offset < lineEnd, !isBlank else { break }
            _ = addChild(.paragraph)
            advanceToNonspace()
            addLine()
        }
    }

    private mutating func continueBlock(_ index: Int) -> Match {
        switch blocks[index].kind {
        case .document, .list:
            return .matched
        case .quote:
            guard indent < 4, peek(nextNonspace) == UInt8(ascii: ">") else { return .failed }
            advanceToNonspace()
            advance(1)
            if isSpaceOrTab(at: offset) { advance(1, byColumns: true) }
            return .matched
        case .item:
            guard let marker = blocks[index].marker else { return .failed }
            if isBlank {
                guard blocks[index].firstChild != -1 else { return .failed }
                advanceToNonspace()
            } else if indent >= marker.markerOffset + marker.padding {
                advance(marker.markerOffset + marker.padding, byColumns: true)
            } else {
                return .failed
            }
            return .matched
        case .heading, .thematicBreak:
            return .failed
        case .paragraph:
            return isBlank ? .failed : .matched
        case .code(let fence):
            guard let fence else {
                if indent >= 4 {
                    advance(4, byColumns: true)
                } else if isBlank {
                    advanceToNonspace()
                } else {
                    return .failed
                }
                return .matched
            }
            if indent < 4, isClosingFence(fence) {
                finalize(index, endLine: lineNumber)
                return .consumedLine
            }
            var remaining = fence.indent
            while remaining > 0, isSpaceOrTab(at: offset) {
                advance(1, byColumns: true)
                remaining -= 1
            }
            return .matched
        }
    }

    private func runLength(of byte: UInt8, at start: Int) -> Int {
        var end = start
        while end < lineEnd, source[end] == byte { end += 1 }
        return end - start
    }

    private func isBlankRest(from start: Int) -> Bool {
        source[min(start, lineEnd)..<lineEnd].allSatisfy(MarkdownText.isSpaceOrTab)
    }

    private func isClosingFence(_ fence: MarkdownBlock.Fence) -> Bool {
        let length = runLength(of: fence.character, at: nextNonspace)
        return length >= fence.length && isBlankRest(from: nextNonspace + length)
    }

    // MARK: 新块

    private enum Started { case container, leaf }

    private mutating func startBlock(in container: Int) -> Started? {
        guard let first = peek(nextNonspace) else { return nil }
        let isIndented = indent >= 4
        if !isIndented {
            switch first {
            case UInt8(ascii: ">"):
                guard openDepth < MarkdownBlockParser.maxDepth else { return nil }
                advanceToNonspace()
                advance(1)
                if isSpaceOrTab(at: offset) { advance(1, byColumns: true) }
                closeUnmatched()
                _ = addChild(.quote)
                return .container
            case UInt8(ascii: "#"):
                if startHeading() { return .leaf }
            case UInt8(ascii: "`"), UInt8(ascii: "~"):
                if startFence(first) { return .leaf }
            case UInt8(ascii: "="), UInt8(ascii: "-"):
                if blocks[container].isParagraph, startSetextHeading(container, underline: first) { return .leaf }
            default:
                break
            }
            if first == UInt8(ascii: "-") || first == UInt8(ascii: "*") || first == UInt8(ascii: "_"), isThematicBreak(first) {
                closeUnmatched()
                _ = addChild(.thematicBreak)
                offset = lineEnd
                return .leaf
            }
        }
        if !isIndented || blocks[container].list != nil, startItem(in: container) { return .container }
        if isIndented, !blocks[tip].isParagraph {
            advance(4, byColumns: true)
            closeUnmatched()
            _ = addChild(.code(fence: nil))
            return .leaf
        }
        return nil
    }

    private mutating func startHeading() -> Bool {
        let level = runLength(of: UInt8(ascii: "#"), at: nextNonspace)
        let textStart = nextNonspace + level
        guard level <= 6, textStart == lineEnd || isSpaceOrTab(at: textStart) else { return false }
        var text = source[textStart..<lineEnd]
        while let last = text.last, MarkdownText.isSpaceOrTab(last) { text.removeLast() }
        // 结尾的一串 `#` 前面有空白才是闭合标记。
        var closing = text
        while closing.last == UInt8(ascii: "#") { closing.removeLast() }
        if closing.last.map(MarkdownText.isSpaceOrTab) ?? true { text = closing }
        closeUnmatched()
        let index = addChild(.heading(level: level))
        blocks[index].content = Array(FormatterText.trimmed(text))
        offset = lineEnd
        return true
    }

    private mutating func startFence(_ character: UInt8) -> Bool {
        let length = runLength(of: character, at: nextNonspace)
        guard length >= 3 else { return false }
        if character == UInt8(ascii: "`"), source[(nextNonspace + length)..<lineEnd].contains(character) { return false }
        closeUnmatched()
        _ = addChild(.code(fence: MarkdownBlock.Fence(character: character, length: length, indent: indent)))
        advanceToNonspace()
        advance(length)
        return true
    }

    private mutating func startSetextHeading(_ container: Int, underline: UInt8) -> Bool {
        guard isBlankRest(from: nextNonspace + runLength(of: underline, at: nextNonspace)) else { return false }
        closeUnmatched()
        extractReferences(container)
        guard !blocks[container].isHidden else {
            blocks[container].isHidden = false
            return false
        }
        blocks[container].kind = .heading(level: underline == UInt8(ascii: "=") ? 1 : 2)
        offset = lineEnd
        return true
    }

    private func isThematicBreak(_ character: UInt8) -> Bool {
        var count = 0
        for byte in source[nextNonspace..<lineEnd] {
            if byte == character {
                count += 1
            } else if !MarkdownText.isSpaceOrTab(byte) {
                return false
            }
        }
        return count >= 3
    }

    private mutating func startItem(in container: Int) -> Bool {
        guard openDepth + 2 <= MarkdownBlockParser.maxDepth, let first = peek(nextNonspace), indent < 4 else { return false }
        var info = MarkdownBlock.ListInfo(isOrdered: false, delimiter: first, start: 0, markerOffset: indent, padding: 0)
        var markerEnd = nextNonspace + 1
        if first.isASCIIDigit {
            markerEnd = nextNonspace
            while markerEnd - nextNonspace < 9, let digit = peek(markerEnd), digit.isASCIIDigit {
                info.start = info.start * 10 + Int(digit - 0x30)
                markerEnd += 1
            }
            guard let delimiter = peek(markerEnd), delimiter == UInt8(ascii: ".") || delimiter == UInt8(ascii: ")") else {
                return false
            }
            info.isOrdered = true
            info.delimiter = delimiter
            markerEnd += 1
        } else if first != UInt8(ascii: "-"), first != UInt8(ascii: "*"), first != UInt8(ascii: "+") {
            return false
        }
        guard markerEnd == lineEnd || isSpaceOrTab(at: markerEnd) else { return false }
        if blocks[container].isParagraph {
            // 只有非空、且从 1 开始的列表项可以打断段落。
            if isBlankRest(from: markerEnd) || (info.isOrdered && info.start != 1) { return false }
        }

        let markerLength = markerEnd - nextNonspace
        advanceToNonspace()
        advance(markerLength, byColumns: true)
        let spacesColumn = column
        let spacesOffset = offset
        repeat {
            advance(1, byColumns: true)
        } while column - spacesColumn < 5 && isSpaceOrTab(at: offset)
        let spaces = column - spacesColumn
        if spaces >= 5 || spaces < 1 || offset >= lineEnd {
            info.padding = markerLength + 1
            column = spacesColumn
            offset = spacesOffset
            isInsideTab = false
            if isSpaceOrTab(at: offset) { advance(1, byColumns: true) }
        } else {
            info.padding = markerLength + spaces
        }

        closeUnmatched()
        let current = blocks[tip].list
        if current == nil || current?.isOrdered != info.isOrdered || current?.delimiter != info.delimiter {
            if current != nil { finalize(tip, endLine: lineNumber - 1) }
            _ = addChild(.list(info))
        }
        let item = addChild(.item)
        blocks[item].marker = info
        return true
    }

    // MARK: 链接引用定义

    /// 取走段落开头的 `[标签]: 地址 "标题"`。
    private mutating func extractReferences(_ index: Int) {
        guard blocks[index].content.first == UInt8(ascii: "[") else {
            blocks[index].isHidden = blocks[index].content.isEmpty
            return
        }
        var scanner = MarkdownLinkScanner(source: blocks[index].content)
        var consumed = 0
        while let (label, reference) = scanner.readDefinition() {
            if references[label] == nil { references[label] = reference }
            consumed = scanner.position
        }
        blocks[index].content.removeSubrange(..<consumed)
        if blocks[index].content.allSatisfy({ $0.isMarkupSpace }) { blocks[index].isHidden = true }
    }
}
