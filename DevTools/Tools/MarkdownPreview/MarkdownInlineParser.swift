import Foundation

/// 链接的标签、地址与标题，行内链接和引用定义共用。
struct MarkdownLinkScanner {
    let source: [UInt8]
    var position = 0

    init(source: [UInt8], position: Int = 0) {
        self.source = source
        self.position = position
    }

    private func peek() -> UInt8? { position < source.count ? source[position] : nil }

    /// 跳过空格，最多跨一个换行。
    mutating func skipSpaces() {
        var sawLineBreak = false
        while let byte = peek(), byte.isMarkupSpace {
            if byte == 0x0A {
                if sawLineBreak { return }
                sawLineBreak = true
            }
            position += 1
        }
    }

    /// `[标签]` 方括号内的范围；标签最长 999 个字符，内部不能有未转义的方括号。
    mutating func readLabel() -> Range<Int>? {
        guard peek() == UInt8(ascii: "[") else { return nil }
        var end = position + 1
        while end < source.count, end - position <= 1000 {
            switch source[end] {
            case UInt8(ascii: "\\"):
                end += end + 1 < source.count && MarkdownText.isPunctuation(source[end + 1]) ? 2 : 1
            case UInt8(ascii: "["):
                return nil
            case UInt8(ascii: "]"):
                let range = (position + 1)..<end
                position = end + 1
                return range
            default:
                end += 1
            }
        }
        return nil
    }

    mutating func readDestination() -> [UInt8]? {
        let start = position
        if peek() == UInt8(ascii: "<") {
            var end = start + 1
            while end < source.count {
                switch source[end] {
                case UInt8(ascii: ">"):
                    position = end + 1
                    return MarkdownText.unescaped(source[(start + 1)..<end])
                case UInt8(ascii: "<"), 0x0A:
                    return nil
                case UInt8(ascii: "\\"):
                    end += end + 1 < source.count && MarkdownText.isPunctuation(source[end + 1]) ? 2 : 1
                default:
                    end += 1
                }
            }
            return nil
        }
        var depth = 0
        scan: while let byte = peek() {
            switch byte {
            case UInt8(ascii: "\\"):
                position += position + 1 < source.count && MarkdownText.isPunctuation(source[position + 1]) ? 2 : 1
            case UInt8(ascii: "("):
                depth += 1
                // 规范允许实现限制括号层数；不设上限时一串 `[a](` 会反复扫到结尾。
                if depth > 32 {
                    position = start
                    return nil
                }
                position += 1
            case UInt8(ascii: ")"):
                if depth == 0 { break scan }
                depth -= 1
                position += 1
            case 0...0x20, 0x7F:
                break scan
            default:
                position += 1
            }
        }
        guard depth == 0 else {
            position = start
            return nil
        }
        return MarkdownText.unescaped(source[start..<position])
    }

    mutating func readTitle() -> [UInt8]? {
        guard let open = peek() else { return nil }
        let close: UInt8
        switch open {
        case UInt8(ascii: "\""), UInt8(ascii: "'"): close = open
        case UInt8(ascii: "("): close = UInt8(ascii: ")")
        default: return nil
        }
        var end = position + 1
        while end < source.count {
            if source[end] == close {
                let title = MarkdownText.unescaped(source[(position + 1)..<end])
                position = end + 1
                return title
            }
            if source[end] == open { return nil }
            end += source[end] == UInt8(ascii: "\\") && end + 1 < source.count ? 2 : 1
        }
        return nil
    }

    /// `(地址 "标题")`，当前位置在 `(` 上。
    mutating func readInlineTarget() -> MarkdownReference? {
        position += 1
        skipSpaces()
        guard let url = readDestination() else { return nil }
        let destinationEnd = position
        skipSpaces()
        let title = position > destinationEnd ? readTitle() : nil
        skipSpaces()
        guard peek() == UInt8(ascii: ")") else { return nil }
        position += 1
        return MarkdownReference(url: url, title: title)
    }

    /// 引用定义。不是定义时返回 nil，此时 `position` 不再有意义。
    mutating func readDefinition() -> (String, MarkdownReference)? {
        guard let label = readLabel(), peek() == UInt8(ascii: ":") else { return nil }
        let name = MarkdownLinkScanner.normalized(source[label])
        guard !name.isEmpty else { return nil }
        position += 1
        skipSpaces()
        let destinationStart = position
        guard let url = readDestination(), position > destinationStart else { return nil }
        let destinationEnd = position
        skipSpaces()
        var title = position > destinationEnd ? readTitle() : nil
        if title == nil { position = destinationEnd }
        if !skipToLineEnd() {
            // 标题后还有别的文字时标题无效，但地址独占一行的话定义仍成立。
            guard title != nil else { return nil }
            title = nil
            position = destinationEnd
            guard skipToLineEnd() else { return nil }
        }
        return (name, MarkdownReference(url: url, title: title))
    }

    private mutating func skipToLineEnd() -> Bool {
        while let byte = peek(), MarkdownText.isSpaceOrTab(byte) { position += 1 }
        guard let byte = peek() else { return true }
        guard byte == 0x0A else { return false }
        position += 1
        return true
    }

    /// 标签比较时不区分大小写，连续空白视为一个空格。
    static func normalized(_ label: ArraySlice<UInt8>) -> String {
        label.split(whereSeparator: { $0.isMarkupSpace })
            .map { String(decoding: $0, as: UTF8.self) }
            .joined(separator: " ")
            .lowercased().uppercased()
    }
}

/// 行内解析，算法取自 CommonMark 规范附录「A parsing strategy」：强调标记与方括号各用一个栈，一次扫描完成。
struct MarkdownInlineParser {

    private enum Piece {
        /// 原样文字，输出时转义。
        case text(Range<Int>)
        /// 还没配对的 `[` 或 `![`，配对后换成 `linkOpen` 或 `imageOpen`。
        case bracket(Range<Int>)
        /// 已经是 HTML 的片段。
        case html([UInt8])
        case code([UInt8])
        /// 强调标记，`closing` 与 `opening` 是配对成功的标签（1 为 em，2 为 strong），按配对先后排列。
        case delimiter(byte: UInt8, count: Int, closing: [UInt8], opening: [UInt8])
        case autolink(url: [UInt8], text: [UInt8])
        case linkOpen(MarkdownReference)
        case linkClose
        case imageOpen(MarkdownReference)
        case imageClose
        case softBreak
        case hardBreak
    }

    private struct Delimiter {
        var piece: Int
        var byte: UInt8
        var count: Int
        var originalCount: Int
        var canOpen: Bool
        var canClose: Bool
        var previous: Int
        var next: Int
    }

    private struct Bracket {
        var piece: Int
        var isImage: Bool
        /// 方括号内文字的起点。
        var textStart: Int
        /// 入栈时强调标记栈的顶端。
        var delimiterBottom: Int
        /// 后面又出现过方括号，其内容不能再当作引用标签。
        var hasNestedBracket = false
    }

    private let source: [UInt8]
    private let references: [String: MarkdownReference]
    private var position = 0
    private var pieces: [Piece] = []
    private var delimiters: [Delimiter] = []
    private var lastDelimiter = -1
    private var brackets: [Bracket] = []
    /// 栈中低于此高度的 `[` 不能再成为链接，因为链接不能嵌套。
    private var inactiveBrackets = 0
    /// 各长度的反引号串最后出现的位置，用来判断是否还有闭合。
    private var lastBacktickRun: [Int: Int]?

    static func render(_ source: ArraySlice<UInt8>, references: [String: MarkdownReference], to out: inout [UInt8]) {
        var parser = MarkdownInlineParser(source: Array(FormatterText.trimmed(source)), references: references)
        parser.parse()
        parser.write(to: &out)
    }

    private init(source: [UInt8], references: [String: MarkdownReference]) {
        self.source = source
        self.references = references
    }

    private mutating func parse() {
        while position < source.count {
            switch source[position] {
            case 0x0A: readLineBreak()
            case UInt8(ascii: "\\"): readBackslash()
            case UInt8(ascii: "`"): readCodeSpan()
            case UInt8(ascii: "*"), UInt8(ascii: "_"): readDelimiter()
            case UInt8(ascii: "["): openBracket(isImage: false)
            case UInt8(ascii: "!") where position + 1 < source.count && source[position + 1] == UInt8(ascii: "["):
                openBracket(isImage: true)
            case UInt8(ascii: "]"): closeBracket()
            case UInt8(ascii: "<"): readAutolink()
            case UInt8(ascii: "&"): readEntity()
            case UInt8(ascii: "h"), UInt8(ascii: "H"): readBareURL()
            default: readText()
            }
        }
        processEmphasis(above: -1)
    }

    // MARK: 文字

    private mutating func appendText(_ range: Range<Int>) {
        if case .text(let last)? = pieces.last, last.upperBound == range.lowerBound {
            pieces[pieces.count - 1] = .text(last.lowerBound..<range.upperBound)
        } else {
            pieces.append(.text(range))
        }
    }

    private mutating func appendText(length: Int) {
        appendText(position..<(position + length))
        position += length
    }

    private mutating func readText() {
        let start = position
        position += 1
        scan: while position < source.count {
            switch source[position] {
            case 0x0A, UInt8(ascii: "\\"), UInt8(ascii: "`"), UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "["),
                 UInt8(ascii: "]"), UInt8(ascii: "!"), UInt8(ascii: "<"), UInt8(ascii: "&"), UInt8(ascii: "h"), UInt8(ascii: "H"):
                break scan
            default:
                position += 1
            }
        }
        appendText(start..<position)
    }

    private mutating func readLineBreak() {
        var isHard = false
        if case .text(let range)? = pieces.last, range.upperBound == position {
            var end = range.upperBound
            while end > range.lowerBound, source[end - 1] == 0x20 { end -= 1 }
            isHard = range.upperBound - end >= 2
            pieces[pieces.count - 1] = .text(range.lowerBound..<end)
        }
        position += 1
        while position < source.count, MarkdownText.isSpaceOrTab(source[position]) { position += 1 }
        pieces.append(isHard ? .hardBreak : .softBreak)
    }

    private mutating func readBackslash() {
        guard position + 1 < source.count else { return appendText(length: 1) }
        let next = source[position + 1]
        if next == 0x0A {
            position += 1
            readLineBreak()
            pieces[pieces.count - 1] = .hardBreak
        } else if MarkdownText.isPunctuation(next) {
            pieces.append(.text((position + 1)..<(position + 2)))
            position += 2
        } else {
            appendText(length: 1)
        }
    }

    private mutating func readEntity() {
        guard let length = MarkdownText.entityLength(source, at: position) else { return appendText(length: 1) }
        pieces.append(.html(Array(source[position..<(position + length)])))
        position += length
    }

    private func backtickRunLength(at start: Int) -> Int {
        var end = start
        while end < source.count, source[end] == UInt8(ascii: "`") { end += 1 }
        return end - start
    }

    private mutating func readCodeSpan() {
        let length = backtickRunLength(at: position)
        if lastBacktickRun == nil {
            var runs: [Int: Int] = [:]
            var index = position
            while index < source.count {
                let run = backtickRunLength(at: index)
                if run > 0 { runs[run] = index }
                index += max(run, 1)
            }
            lastBacktickRun = runs
        }
        guard let last = lastBacktickRun?[length], last > position else { return appendText(length: length) }
        let start = position + length
        var end = start
        while true {
            let run = backtickRunLength(at: end)
            if run == length { break }
            end += max(run, 1)
        }
        position = end + length
        var content = source[start..<end].map { $0 == 0x0A ? 0x20 : $0 }
        if content.count >= 2, content.first == 0x20, content.last == 0x20, content.contains(where: { $0 != 0x20 }) {
            content.removeFirst()
            content.removeLast()
        }
        pieces.append(.code(content))
    }

    // MARK: 自动链接

    private mutating func readAutolink() {
        let start = position + 1
        var end = start
        while end < source.count, source[end] > 0x20, source[end] != UInt8(ascii: "<"), source[end] != UInt8(ascii: ">") { end += 1 }
        guard end < source.count, source[end] == UInt8(ascii: ">") else { return appendText(length: 1) }
        let text = Array(source[start..<end])
        if MarkdownInlineParser.hasScheme(text) {
            pieces.append(.autolink(url: text, text: text))
        } else if MarkdownInlineParser.isEmail(text) {
            pieces.append(.autolink(url: Array("mailto:".utf8) + text, text: text))
        } else {
            return appendText(length: 1)
        }
        position = end + 1
    }

    private static func hasScheme(_ text: [UInt8]) -> Bool {
        guard let colon = text.firstIndex(of: UInt8(ascii: ":")), (2...32).contains(colon), text[0].isASCIILetter else { return false }
        return text[..<colon].allSatisfy {
            $0.isASCIILetter || $0.isASCIIDigit || $0 == UInt8(ascii: "+") || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "-")
        }
    }

    private static func isEmail(_ text: [UInt8]) -> Bool {
        let parts = text.split(separator: UInt8(ascii: "@"), omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let isLocalValid = parts[0].allSatisfy {
            $0.isASCIILetter || $0.isASCIIDigit || ".!#$%&'*+/=?^_`{|}~-".utf8.contains($0)
        }
        let hyphen = UInt8(ascii: "-")
        return isLocalValid && parts[1].split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false).allSatisfy { label in
            (1...63).contains(label.count) && label.first != hyphen && label.last != hyphen
                && label.allSatisfy { $0.isASCIILetter || $0.isASCIIDigit || $0 == hyphen }
        }
    }

    private mutating func readBareURL() {
        guard let end = bareURLEnd() else { return readText() }
        let url = Array(source[position..<end])
        pieces.append(.autolink(url: url, text: url))
        position = end
    }

    private func bareURLEnd() -> Int? {
        let scheme = source[position..<min(position + 8, source.count)].map { $0.asciiLowercased }
        let prefixLength = scheme.starts(with: "https://".utf8) ? 8 : scheme.starts(with: "http://".utf8) ? 7 : 0
        guard prefixLength > 0 else { return nil }
        if let previous = scalar(before: position) {
            if previous.properties.isAlphabetic || previous.properties.numericType != nil || "_/:@.-".unicodeScalars.contains(previous) {
                return nil
            }
        }
        var end = position
        var opens = 0
        var closes = 0
        scan: while end < source.count {
            switch source[end] {
            case 0...0x20, UInt8(ascii: "<"), UInt8(ascii: ">"), UInt8(ascii: "\""), UInt8(ascii: "`"): break scan
            case UInt8(ascii: "]") where !brackets.isEmpty: break scan
            case 0xE3 where source[end...].starts(with: [0xE3, 0x80, 0x80]): break scan
            case UInt8(ascii: "("): opens += 1
            case UInt8(ascii: ")"): closes += 1
            default: break
            }
            end += 1
        }
        while end > position {
            let last = source[end - 1]
            if last == UInt8(ascii: ")"), closes > opens {
                closes -= 1
            } else if !".,;:!?'*_~".utf8.contains(last) {
                break
            }
            end -= 1
        }
        return end - position > prefixLength ? end : nil
    }

    private func scalar(before index: Int) -> Unicode.Scalar? {
        guard index > 0 else { return nil }
        var start = index - 1
        while start > 0, source[start] & 0xC0 == 0x80 { start -= 1 }
        return String(decoding: source[start..<index], as: UTF8.self).unicodeScalars.last
    }

    private func scalar(at index: Int) -> Unicode.Scalar? {
        guard index < source.count else { return nil }
        var end = index + 1
        while end < source.count, source[end] & 0xC0 == 0x80 { end += 1 }
        return String(decoding: source[index..<end], as: UTF8.self).unicodeScalars.first
    }

    // MARK: 强调

    private static func isPunctuation(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation,
             .finalPunctuation, .otherPunctuation, .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
            return true
        default:
            return false
        }
    }

    /// 中日韩文字之间不用空格分词。
    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x11FF, 0x2E80...0xA4CF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFFEF, 0x20000...0x3FFFF:
            return true
        default:
            return false
        }
    }

    private mutating func readDelimiter() {
        let byte = source[position]
        var end = position
        while end < source.count, source[end] == byte { end += 1 }
        let before = scalar(before: position)
        let after = scalar(at: end)
        let isAfterSpace = before?.properties.isWhitespace ?? true
        let isBeforeSpace = after?.properties.isWhitespace ?? true
        let isAfterPunctuation = before.map(MarkdownInlineParser.isPunctuation) ?? false
        let isBeforePunctuation = after.map(MarkdownInlineParser.isPunctuation) ?? false

        let isUnderscore = byte == UInt8(ascii: "_")
        // 规范假定词与词之间有空格，`**注意：**请` 会因此不加粗。`*` 紧邻中日韩文字时按有空格处理。
        let isAfterCJK = !isUnderscore && (before.map(MarkdownInlineParser.isCJK) ?? false)
        let isBeforeCJK = !isUnderscore && (after.map(MarkdownInlineParser.isCJK) ?? false)
        let isLeft = !isBeforeSpace && (!isBeforePunctuation || isAfterSpace || isAfterPunctuation || isAfterCJK)
        let isRight = !isAfterSpace && (!isAfterPunctuation || isBeforeSpace || isBeforePunctuation || isBeforeCJK)

        let count = end - position
        let index = delimiters.count
        delimiters.append(Delimiter(
            piece: pieces.count, byte: byte, count: count, originalCount: count,
            canOpen: isLeft && (!isUnderscore || !isRight || isAfterPunctuation),
            canClose: isRight && (!isUnderscore || !isLeft || isBeforePunctuation),
            previous: lastDelimiter, next: -1))
        if lastDelimiter != -1 { delimiters[lastDelimiter].next = index }
        lastDelimiter = index
        pieces.append(.delimiter(byte: byte, count: count, closing: [], opening: []))
        position = end
    }

    private mutating func remove(_ index: Int) {
        let delimiter = delimiters[index]
        if delimiter.previous != -1 { delimiters[delimiter.previous].next = delimiter.next }
        if delimiter.next != -1 { delimiters[delimiter.next].previous = delimiter.previous } else { lastDelimiter = delimiter.previous }
    }

    /// 配对栈中 `bottom` 之上的强调标记，结束后把它们全部出栈。
    private mutating func processEmphasis(above bottom: Int) {
        var first = lastDelimiter
        while first != -1, delimiters[first].previous > bottom { first = delimiters[first].previous }
        guard first > bottom else { return }

        // 各类闭合标记上次查找失败的位置，再往下不会有可配对的开始标记。
        var searchBottoms = [Int](repeating: bottom, count: 12)
        var closer = first
        while closer != -1 {
            guard delimiters[closer].canClose else {
                closer = delimiters[closer].next
                continue
            }
            let current = delimiters[closer]
            let slot = (current.byte == UInt8(ascii: "_") ? 0 : 6) + (current.canOpen ? 3 : 0) + current.originalCount % 3
            var opener = current.previous
            var isFound = false
            while opener > searchBottoms[slot] {
                let candidate = delimiters[opener]
                let isOddMatch = (current.canOpen || candidate.canClose) && current.originalCount % 3 != 0
                    && (candidate.originalCount + current.originalCount) % 3 == 0
                if candidate.byte == current.byte, candidate.canOpen, !isOddMatch {
                    isFound = true
                    break
                }
                opener = candidate.previous
            }
            guard isFound else {
                searchBottoms[slot] = current.previous
                let next = current.next
                if !current.canOpen { remove(closer) }
                closer = next
                continue
            }
            pair(opener: opener, closer: closer)
            // 两者之间的标记不会再配对。
            delimiters[opener].next = closer
            delimiters[closer].previous = opener
            if delimiters[opener].count == 0 { remove(opener) }
            if delimiters[closer].count == 0 {
                let next = delimiters[closer].next
                remove(closer)
                closer = next
            }
        }
        while lastDelimiter > bottom { remove(lastDelimiter) }
    }

    private mutating func pair(opener: Int, closer: Int) {
        let open = delimiters[opener].count
        let close = delimiters[closer].count
        // `***a***` 输出为 strong 在外、em 在内。
        let isTriple = open >= 3 && close >= 3 && open % 2 == 1 && close % 2 == 1
        let used = open >= 2 && close >= 2 && !isTriple ? 2 : 1
        delimiters[opener].count -= used
        delimiters[closer].count -= used
        if case .delimiter(let byte, let count, let closing, var opening) = pieces[delimiters[opener].piece] {
            opening.append(UInt8(used))
            pieces[delimiters[opener].piece] = .delimiter(byte: byte, count: count - used, closing: closing, opening: opening)
        }
        if case .delimiter(let byte, let count, var closing, let opening) = pieces[delimiters[closer].piece] {
            closing.append(UInt8(used))
            pieces[delimiters[closer].piece] = .delimiter(byte: byte, count: count - used, closing: closing, opening: opening)
        }
    }

    // MARK: 链接与图片

    private mutating func openBracket(isImage: Bool) {
        if !brackets.isEmpty { brackets[brackets.count - 1].hasNestedBracket = true }
        let length = isImage ? 2 : 1
        brackets.append(Bracket(piece: pieces.count, isImage: isImage, textStart: position + length, delimiterBottom: lastDelimiter))
        pieces.append(.bracket(position..<(position + length)))
        position += length
    }

    private mutating func closeBracket() {
        guard let opener = brackets.popLast() else { return appendText(length: 1) }
        let isActive = opener.isImage || brackets.count >= inactiveBrackets
        inactiveBrackets = min(inactiveBrackets, brackets.count)
        guard isActive, let target = readTarget(of: opener) else {
            pieces.append(.text(position..<(position + 1)))
            position += 1
            return
        }
        processEmphasis(above: opener.delimiterBottom)
        pieces[opener.piece] = opener.isImage ? .imageOpen(target) : .linkOpen(target)
        pieces.append(opener.isImage ? .imageClose : .linkClose)
        if !opener.isImage { inactiveBrackets = brackets.count }
    }

    /// `]` 之后的地址或引用标签；成功时 `position` 移到链接末尾。
    private mutating func readTarget(of opener: Bracket) -> MarkdownReference? {
        let textEnd = position
        var scanner = MarkdownLinkScanner(source: source, position: position + 1)
        if position + 1 < source.count, source[position + 1] == UInt8(ascii: "("), let target = scanner.readInlineTarget() {
            position = scanner.position
            return target
        }
        guard !references.isEmpty else { return nil }
        scanner.position = position + 1
        var label = opener.textStart..<textEnd
        var end = position + 1
        if let explicit = scanner.readLabel() {
            end = scanner.position
            if !explicit.isEmpty {
                label = explicit
            } else if opener.hasNestedBracket {
                return nil
            }
        } else if opener.hasNestedBracket {
            return nil
        }
        guard label.count <= 1000, let target = references[MarkdownLinkScanner.normalized(source[label])] else { return nil }
        position = end
        return target
    }

    // MARK: 输出

    private func write(to out: inout [UInt8]) {
        /// 图片的替代文字只取纯文本；链接内的自动链接不再加标签。
        var imageDepth = 0
        var linkDepth = 0
        var outerImage: MarkdownReference?

        for piece in pieces {
            switch piece {
            case .text(let range), .bracket(let range):
                for byte in source[range] { appendText(byte, inAttribute: imageDepth > 0, to: &out) }
            case .html(let bytes):
                out.append(contentsOf: bytes)
            case .code(let bytes):
                if imageDepth == 0 { out.append(contentsOf: "<code>".utf8) }
                for byte in bytes { appendText(byte, inAttribute: imageDepth > 0, to: &out) }
                if imageDepth == 0 { out.append(contentsOf: "</code>".utf8) }
            case .delimiter(let byte, let count, let closing, let opening):
                if imageDepth == 0 {
                    for used in closing { out.append(contentsOf: (used == 2 ? "</strong>" : "</em>").utf8) }
                }
                out.append(contentsOf: repeatElement(byte, count: count))
                if imageDepth == 0 {
                    for used in opening.reversed() { out.append(contentsOf: (used == 2 ? "<strong>" : "<em>").utf8) }
                }
            case .autolink(let url, let text):
                let isLinked = imageDepth == 0 && linkDepth == 0
                if isLinked { writeLinkStart(MarkdownReference(url: url, title: nil), to: &out) }
                for byte in text { appendText(byte, inAttribute: imageDepth > 0, to: &out) }
                if isLinked { out.append(contentsOf: "</a>".utf8) }
            case .linkOpen(let target):
                if imageDepth == 0 { writeLinkStart(target, to: &out) }
                linkDepth += 1
            case .linkClose:
                if imageDepth == 0 { out.append(contentsOf: "</a>".utf8) }
                linkDepth -= 1
            case .imageOpen(let target):
                if imageDepth == 0 {
                    outerImage = target
                    out.append(contentsOf: "<img src=\"".utf8)
                    if !MarkdownInlineParser.isScriptURL(target.url, allowsImageData: true) { writeAttribute(target.url, to: &out) }
                    out.append(contentsOf: "\" alt=\"".utf8)
                }
                imageDepth += 1
            case .imageClose:
                imageDepth -= 1
                if imageDepth == 0 {
                    out.append(UInt8(ascii: "\""))
                    writeTitle(outerImage?.title, to: &out)
                    out.append(UInt8(ascii: ">"))
                }
            case .softBreak:
                out.append(0x0A)
            case .hardBreak:
                if imageDepth == 0 { out.append(contentsOf: "<br>".utf8) }
                out.append(0x0A)
            }
        }
    }

    private func appendText(_ byte: UInt8, inAttribute: Bool, to out: inout [UInt8]) {
        if inAttribute, byte == UInt8(ascii: "\"") {
            out.append(contentsOf: "&quot;".utf8)
        } else {
            MarkdownText.appendEscaped(byte, to: &out)
        }
    }

    private func writeAttribute(_ value: [UInt8], to out: inout [UInt8]) {
        for byte in value { appendText(byte, inAttribute: true, to: &out) }
    }

    private func writeTitle(_ title: [UInt8]?, to out: inout [UInt8]) {
        guard let title, !title.isEmpty else { return }
        out.append(contentsOf: " title=\"".utf8)
        writeAttribute(title, to: &out)
        out.append(UInt8(ascii: "\""))
    }

    private func writeLinkStart(_ target: MarkdownReference, to out: inout [UInt8]) {
        out.append(contentsOf: "<a".utf8)
        if !MarkdownInlineParser.isScriptURL(target.url, allowsImageData: false) {
            out.append(contentsOf: " href=\"".utf8)
            writeAttribute(target.url, to: &out)
            out.append(UInt8(ascii: "\""))
        }
        writeTitle(target.title, to: &out)
        out.append(UInt8(ascii: ">"))
    }

    /// 点击后能在预览页执行脚本的地址。浏览器会忽略协议名前的控制字符与其中的换行、Tab。
    private static func isScriptURL(_ url: [UInt8], allowsImageData: Bool) -> Bool {
        let compact = url.lazy.filter { $0 > 0x20 }.prefix(32).map { $0.asciiLowercased }
        if compact.starts(with: "javascript:".utf8) || compact.starts(with: "vbscript:".utf8) { return true }
        guard compact.starts(with: "data:".utf8) else { return false }
        return !(allowsImageData && compact.starts(with: "data:image/".utf8))
    }
}

/// 把块树写成 HTML。
struct MarkdownRenderer {
    let blocks: [MarkdownBlock]
    let references: [String: MarkdownReference]
    private var out: [UInt8] = []

    init(blocks: [MarkdownBlock], references: [String: MarkdownReference]) {
        self.blocks = blocks
        self.references = references
    }

    mutating func render() -> String {
        var index = blocks[0].firstChild
        var needsSeparator = false
        while index > 0 {
            let block = blocks[index]
            if !block.isHidden {
                if needsSeparator { out.append(0x0A) }
                needsSeparator = false
                open(block)
                if block.isContainer, block.firstChild != -1 {
                    index = block.firstChild
                    continue
                }
                close(index)
                needsSeparator = separatesNext(index)
            }
            // 走到末尾的子块时逐级返回，写出各层的闭标签。
            var current = index
            while current > 0, blocks[current].next == -1 {
                current = blocks[current].parent
                if current > 0 {
                    close(current)
                    needsSeparator = separatesNext(current)
                }
            }
            index = current > 0 ? blocks[current].next : 0
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// 紧凑列表的段落不带 `<p>`。
    private func isBareParagraph(_ block: MarkdownBlock) -> Bool {
        guard block.isParagraph, case .item = blocks[block.parent].kind else { return false }
        return blocks[blocks[block.parent].parent].isTight
    }

    private func separatesNext(_ index: Int) -> Bool {
        if case .item = blocks[index].kind { return false }
        return !isBareParagraph(blocks[index])
    }

    private mutating func write(_ text: String) { out.append(contentsOf: text.utf8) }

    private mutating func open(_ block: MarkdownBlock) {
        switch block.kind {
        case .document: break
        case .quote: write("<blockquote>")
        case .item: write("<li>")
        case .list(let info):
            write(!info.isOrdered ? "<ul>" : info.start == 1 ? "<ol>" : "<ol start=\"\(info.start)\">")
        case .thematicBreak: write("<hr>")
        case .paragraph:
            let isBare = isBareParagraph(block)
            if !isBare { write("<p>") }
            MarkdownInlineParser.render(block.content[...], references: references, to: &out)
            if !isBare { write("</p>") }
        case .heading(let level):
            write("<h\(level)>")
            MarkdownInlineParser.render(block.content[...], references: references, to: &out)
            write("</h\(level)>")
        case .code(let fence):
            writeCode(block.content, isFenced: fence != nil)
        }
    }

    private mutating func close(_ index: Int) {
        switch blocks[index].kind {
        case .quote: write("</blockquote>")
        case .item: write("</li>")
        case .list(let info): write(info.isOrdered ? "</ol>" : "</ul>")
        case .document, .thematicBreak, .paragraph, .heading, .code: break
        }
    }

    /// 围栏代码块的首行是语言说明。
    private mutating func writeCode(_ content: [UInt8], isFenced: Bool) {
        var body = content[...]
        write("<pre><code")
        if isFenced {
            let infoEnd = body.firstIndex(of: 0x0A) ?? body.endIndex
            let info = body[..<infoEnd]
            body = infoEnd < body.endIndex ? body[(infoEnd + 1)...] : []
            if let language = info.split(whereSeparator: { $0.isMarkupSpace }).first {
                write(" class=\"language-")
                for byte in MarkdownText.unescaped(language) {
                    if byte == UInt8(ascii: "\"") { write("&quot;") } else { MarkdownText.appendEscaped(byte, to: &out) }
                }
                write("\"")
            }
        }
        write(">")
        if body.last == 0x0A { body.removeLast() }
        for byte in body { MarkdownText.appendEscaped(byte, to: &out) }
        write("</code></pre>")
    }
}
