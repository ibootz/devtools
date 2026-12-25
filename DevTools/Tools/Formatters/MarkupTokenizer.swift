import Foundation

/// 标记类语言的词法模式：HTML、ERB 模板、XML。
enum MarkupMode {
    case html
    case erb
    case xml
}

/// 标记语言 token，只记录在源码中的位置，不改写原文。
struct MarkupToken: Equatable {
    enum Kind: Equatable {
        /// `<!DOCTYPE …>` 等声明
        case declaration
        case processingInstruction
        case comment
        case cdata
        case openTag
        /// `<br>` 等空元素，或以 `/>` 结尾的标签
        case selfClosingTag
        case closeTag
        /// `<script>`、`<pre>` 等：内容不含标签，直到对应的结束标签为止。
        case rawElement
        /// `<% … %>`
        case template
        case text
    }

    let kind: Kind
    let range: Range<Int>
    /// 标签名。HTML 与 ERB 已转小写，XML 区分大小写。
    var name = ""
    /// 仅对 `rawElement`：开始标签与结束标签之间的部分。
    var content = 0..<0
}

/// HTML / ERB / XML 共用的词法分析器。
struct MarkupTokenizer {
    let bytes: [UInt8]
    let mode: MarkupMode
    private var i = 0

    static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input",
        "link", "meta", "param", "source", "track", "wbr"
    ]

    /// 默认样式下为块级（或列表、表格的一部分），以及 SVG 中不排版文字的元素。
    static let blockElements: Set<String> = [
        "address", "article", "aside", "blockquote", "body", "br", "caption", "center", "col", "colgroup",
        "dd", "details", "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer",
        "form", "frame", "frameset", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hgroup", "hr",
        "html", "legend", "li", "main", "menu", "nav", "ol", "optgroup", "option", "p", "pre", "search",
        "section", "summary", "table", "tbody", "td", "tfoot", "th", "thead", "title", "tr", "ul", "xmp",
        "animate", "animatemotion", "animatetransform", "circle", "clippath", "defs", "desc", "ellipse",
        "filter", "foreignobject", "g", "image", "line", "lineargradient", "marker", "mask", "metadata",
        "path", "pattern", "polygon", "polyline", "radialgradient", "rect", "stop", "symbol", "text", "use"
    ]

    /// 对外是行内内容、内部自成一块的元素。
    static let inlineBlockElements: Set<String> = [
        "audio", "button", "canvas", "math", "object", "select", "svg", "video"
    ]

    /// 内容不解析标签的元素（HTML 标准 §13.1.2），另加内容逐字有意义的 `pre`。
    private static let rawElements: Set<String> = [
        "script", "style", "pre", "textarea", "title", "xmp", "iframe", "noembed", "noframes"
    ]

    init(_ bytes: [UInt8], mode: MarkupMode) {
        self.bytes = bytes
        self.mode = mode
    }

    static func tokenize(_ bytes: [UInt8], mode: MarkupMode) throws -> [MarkupToken] {
        var tokenizer = MarkupTokenizer(bytes, mode: mode)
        return try tokenizer.run()
    }

    private var n: Int { bytes.count }

    private func byte(at index: Int) -> UInt8 { index < n ? bytes[index] : 0 }

    private func starts(with text: StaticString, at index: Int) -> Bool {
        let length = text.utf8CodeUnitCount
        guard index + length <= n else { return false }
        for k in 0..<length where bytes[index + k].asciiLowercased != text.utf8Start[k] { return false }
        return true
    }

    private func isTemplateStart(at index: Int) -> Bool {
        mode == .erb && bytes[index] == UInt8(ascii: "<") && byte(at: index + 1) == UInt8(ascii: "%")
    }

    private func isMarkupStart(at index: Int) -> Bool {
        guard bytes[index] == UInt8(ascii: "<"), index + 1 < n else { return false }
        if isTemplateStart(at: index) { return true }
        switch bytes[index + 1] {
        case UInt8(ascii: "!"), UInt8(ascii: "?"), UInt8(ascii: "/"): return true
        case let next: return next.isASCIILetter || (mode == .xml && (next >= 0x80 || next == UInt8(ascii: "_")))
        }
    }

    private mutating func run() throws -> [MarkupToken] {
        var tokens: [MarkupToken] = []
        while i < n {
            let start = i
            guard isMarkupStart(at: i) else {
                i += 1
                while i < n, !isMarkupStart(at: i) { i += 1 }
                tokens.append(MarkupToken(kind: .text, range: start..<i))
                continue
            }
            if isTemplateStart(at: i) {
                try skipTemplate()
                tokens.append(MarkupToken(kind: .template, range: start..<i))
            } else if starts(with: "<!--", at: i) {
                try skipComment()
                tokens.append(MarkupToken(kind: .comment, range: start..<i))
            } else if starts(with: "<![cdata[", at: i) {
                try skip(past: "]]>", from: i + 9, orThrow: "CDATA 未闭合（缺少 ]]>）")
                tokens.append(MarkupToken(kind: .cdata, range: start..<i))
            } else if byte(at: i + 1) == UInt8(ascii: "!") {
                try skipDeclaration()
                tokens.append(MarkupToken(kind: .declaration, range: start..<i))
            } else if byte(at: i + 1) == UInt8(ascii: "?") {
                try skip(past: "?>", from: i + 2, orThrow: "处理指令未闭合（缺少 ?>）")
                tokens.append(MarkupToken(kind: .processingInstruction, range: start..<i))
            } else if byte(at: i + 1) == UInt8(ascii: "/") {
                tokens.append(try scanCloseTag())
            } else {
                tokens.append(try scanOpenTag())
            }
        }
        return tokens
    }

    // MARK: - 注释、声明与模板标签

    private mutating func skip(past target: StaticString, from start: Int, orThrow message: String) throws {
        guard let end = FormatterText.find(target, in: bytes, from: start) else {
            throw FormatterError.malformed(message)
        }
        i = end + target.utf8CodeUnitCount
    }

    private mutating func skipTemplate() throws {
        try skip(past: "%>", from: i + 2, orThrow: "ERB 标签未闭合（缺少 %>）")
    }

    private mutating func skipComment() throws {
        if mode != .xml {
            // HTML 里 `<!-->`、`<!--->` 就是完整的空注释
            if starts(with: "<!-->", at: i) { i += 5; return }
            if starts(with: "<!--->", at: i) { i += 6; return }
        }
        try skip(past: "-->", from: i + 4, orThrow: "HTML/XML 注释未闭合（缺少 -->）")
    }

    /// `<!DOCTYPE ...>` 或 `<!ENTITY ...>`。内部子集 `[...]` 里的 `>` 以及引号、注释里的内容不视为结束。
    private mutating func skipDeclaration() throws {
        i += 2
        var bracketDepth = 0
        while i < n {
            if isTemplateStart(at: i) {
                try skipTemplate()
                continue
            }
            switch bytes[i] {
            case UInt8(ascii: "<") where bracketDepth > 0 && starts(with: "<!--", at: i):
                try skipComment()
                continue
            case UInt8(ascii: "<") where bracketDepth > 0 && byte(at: i + 1) == UInt8(ascii: "?"):
                try skip(past: "?>", from: i + 2, orThrow: "处理指令未闭合（缺少 ?>）")
                continue
            case UInt8(ascii: "\""), UInt8(ascii: "'"):
                if let close = bytes[(i + 1)...].firstIndex(of: bytes[i]) {
                    i = close
                }
            case UInt8(ascii: "["):
                bracketDepth += 1
            case UInt8(ascii: "]"):
                bracketDepth = max(0, bracketDepth - 1)
            case UInt8(ascii: ">") where bracketDepth == 0:
                i += 1
                return
            default:
                break
            }
            i += 1
        }
        throw FormatterError.malformed("声明未闭合（缺少 >）")
    }

    // MARK: - 标签

    private func isNameEnd(_ c: UInt8) -> Bool {
        c.isMarkupSpace || c == UInt8(ascii: ">") || c == UInt8(ascii: "/")
    }

    private func tagName(_ range: Range<Int>) -> String {
        if mode == .xml { return String(decoding: bytes[range], as: UTF8.self) }
        return String(decoding: bytes[range].lazy.map(\.asciiLowercased), as: UTF8.self)
    }

    private mutating func scanCloseTag() throws -> MarkupToken {
        let start = i
        var nameStart = i + 2
        while nameStart < n, bytes[nameStart].isMarkupSpace { nameStart += 1 }
        var nameEnd = nameStart
        while nameEnd < n, !isNameEnd(bytes[nameEnd]), !isTemplateStart(at: nameEnd) { nameEnd += 1 }
        guard nameEnd > nameStart else {
            throw FormatterError.malformed("结束标签缺少名称")
        }
        i = nameEnd
        while i < n, bytes[i] != UInt8(ascii: ">") {
            if isTemplateStart(at: i) { try skipTemplate() } else { i += 1 }
        }
        guard i < n else {
            throw FormatterError.malformed("结束标签未闭合（缺少 >）")
        }
        i += 1
        return MarkupToken(kind: .closeTag, range: start..<i, name: tagName(nameStart..<nameEnd))
    }

    private mutating func scanOpenTag() throws -> MarkupToken {
        let start = i
        i += 1
        while i < n, !isNameEnd(bytes[i]), !isTemplateStart(at: i) { i += 1 }
        let name = tagName((start + 1)..<i)
        let hasSlash = try skipAttributes()
        let openEnd = i

        if hasSlash || (mode != .xml && MarkupTokenizer.voidElements.contains(name)) {
            return MarkupToken(kind: .selfClosingTag, range: start..<openEnd, name: name)
        }
        guard mode != .xml, MarkupTokenizer.rawElements.contains(name) else {
            return MarkupToken(kind: .openTag, range: start..<openEnd, name: name)
        }
        guard let closeStart = rawElementEnd(name, from: openEnd),
              let closeEnd = bytes[closeStart...].firstIndex(of: UInt8(ascii: ">")) else {
            throw FormatterError.malformed("<\(name)> 标签未闭合")
        }
        i = closeEnd + 1
        return MarkupToken(kind: .rawElement, range: start..<i, name: name, content: openEnd..<closeStart)
    }

    /// 跳过属性直到 `>` 之后，返回标签是否以 `/>` 结尾。
    /// 引号只在 `=` 之后才是定界符，`<a title=it's>` 里的撇号是值的一部分。
    private mutating func skipAttributes() throws -> Bool {
        var afterEquals = false
        var hasSlash = false
        while i < n {
            if isTemplateStart(at: i) {
                try skipTemplate()
                afterEquals = false
                hasSlash = false
                continue
            }
            let c = bytes[i]
            if c.isMarkupSpace {
                i += 1
                continue
            }
            if afterEquals, c == UInt8(ascii: "\"") || c == UInt8(ascii: "'") {
                try skipQuotedValue(c)
            } else if c == UInt8(ascii: ">") {
                i += 1
                return hasSlash
            } else if afterEquals {
                while i < n, !bytes[i].isMarkupSpace, bytes[i] != UInt8(ascii: ">") {
                    if isTemplateStart(at: i) { try skipTemplate() } else { i += 1 }
                }
            } else if c == UInt8(ascii: "/") || c == UInt8(ascii: "=") {
                i += 1
                hasSlash = c == UInt8(ascii: "/")
                afterEquals = c == UInt8(ascii: "=")
                continue
            } else if c == UInt8(ascii: "<") {
                break
            } else {
                while i < n, !isNameEnd(bytes[i]), bytes[i] != UInt8(ascii: "="), bytes[i] != UInt8(ascii: "<") { i += 1 }
            }
            afterEquals = false
            hasSlash = false
        }
        throw FormatterError.malformed("标签未闭合（缺少 >）")
    }

    private mutating func skipQuotedValue(_ quote: UInt8) throws {
        i += 1
        while i < n, bytes[i] != quote {
            if isTemplateStart(at: i) { try skipTemplate() } else { i += 1 }
        }
        i += 1
    }

    /// 原始文本元素的结束标签 `</name` 的起点，大小写不敏感。
    private func rawElementEnd(_ name: String, from start: Int) -> Int? {
        let name = Array(name.utf8)
        var search = start
        while let candidate = FormatterText.find("</", in: bytes, from: search) {
            let nameEnd = candidate + 2 + name.count
            if nameEnd <= n, zip(bytes[(candidate + 2)..<nameEnd], name).allSatisfy({ $0.asciiLowercased == $1 }),
               nameEnd == n || isNameEnd(bytes[nameEnd]) {
                return candidate
            }
            search = candidate + 2
        }
        return nil
    }
}
