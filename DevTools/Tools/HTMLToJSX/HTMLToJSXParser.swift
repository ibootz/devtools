import Foundation

// MARK: - 解析结果

struct HTMLAttribute {
    var name: String
    var value: String?
}

struct HTMLTag {
    /// JSX 中使用的标签名：HTML 元素转小写，SVG 元素恢复驼峰，组件名原样。
    var name: String
    /// 小写的源码标签名，用来配对闭标签。
    var lower: String
    /// 首字母大写、又不是大写书写的 HTML 元素，视为 React 组件。
    var isComponent: Bool
    var attributes: [HTMLAttribute]
    /// 直接子节点里有空白以外的内容。
    var hasContent = false
    /// 直接子节点里有空白以外的文字。
    var hasText = false

    /// 名称带连字符的自定义元素，React 把属性原样交给它，不做改名。
    var isCustomElement: Bool { !isComponent && lower.contains("-") && !HTMLElementTable.hyphenatedSVGNames.contains(lower) }
}

/// 元素嵌套关系以开、闭标记的先后表示。不建树，处理几万层嵌套时才不会耗尽调用栈。
struct HTMLItem {
    enum Kind {
        case open, close, void
        /// 内容不解析标签的元素，`range` 为内容。
        case raw
        case text, cdata, comment
    }

    var kind: Kind
    /// 开、闭标记及 `void`、`raw` 对应的标签下标，其余为 -1。
    var tag = -1
    var range = 0..<0
}

enum HTMLElementTable {
    /// 内容不解析内部标签的元素。
    static let raw: Set<String> = ["script", "style", "textarea", "title", "xmp", "iframe", "noembed", "noframes"]

    /// 自身不显示、也不隔断两侧文字的元素。
    static let transparent: Set<String> = [
        "script", "style", "template", "link", "meta", "base", "param", "source", "track", "area", "noscript"
    ]

    static let hyphenatedSVGNames: Set<String> = [
        "annotation-xml", "color-profile", "font-face", "font-face-src", "font-face-uri",
        "font-face-format", "font-face-name", "missing-glyph"
    ]

    /// 只能是 HTML 元素而不会是组件的名称；全大写书写时据此转成小写。
    static let inline: Set<String> = [
        "a", "abbr", "acronym", "area", "audio", "b", "base", "bdi", "bdo", "big", "button", "canvas", "cite",
        "code", "data", "datalist", "del", "dfn", "em", "embed", "font", "i", "iframe", "img", "input", "ins",
        "kbd", "label", "link", "map", "mark", "math", "meta", "meter", "noscript", "object", "output", "param",
        "picture", "progress", "q", "rp", "rt", "ruby", "s", "samp", "script", "select", "slot", "small",
        "source", "span", "strike", "strong", "style", "sub", "sup", "svg", "template", "textarea", "time",
        "track", "tt", "u", "var", "video", "wbr"
    ]

    /// SVG 元素名区分大小写，HTML 源码可以写成小写，由解析器改回（HTML 标准 §13.2.6.5）。
    static let svgNames: [String: String] = Dictionary(uniqueKeysWithValues: """
        altGlyph altGlyphDef altGlyphItem animateColor animateMotion animateTransform clipPath feBlend \
        feColorMatrix feComponentTransfer feComposite feConvolveMatrix feDiffuseLighting feDisplacementMap \
        feDistantLight feDropShadow feFlood feFuncA feFuncB feFuncG feFuncR feGaussianBlur feImage feMerge \
        feMergeNode feMorphology feOffset fePointLight feSpecularLighting feSpotLight feTile feTurbulence \
        foreignObject glyphRef linearGradient radialGradient textPath
        """.split(separator: " ").map { ($0.lowercased(), String($0)) })

    /// 可省略闭标签的元素，遇到右侧任一未闭合的元素时先将其闭合（HTML 标准 §13.1.2.4）。
    static let impliedEnds: [String: Set<String>] = [
        "body": ["head"], "li": ["li"], "p": ["p"], "dt": ["dt", "dd"], "dd": ["dt", "dd"],
        "rt": ["rt", "rp"], "rp": ["rt", "rp"],
        "option": ["option"], "optgroup": ["option", "optgroup"],
        "td": ["td", "th"], "th": ["td", "th"], "tr": ["td", "th", "tr"],
        "tbody": ["td", "th", "tr", "thead", "tbody", "tfoot"],
        "tfoot": ["td", "th", "tr", "thead", "tbody", "tfoot"]
    ]
}

// MARK: - 解析器

struct HTMLParser {
    let bytes: [UInt8]
    private var pos = 0
    private(set) var items: [HTMLItem] = []
    private(set) var tags: [HTMLTag] = []
    /// 根层级有空白以外的文字。
    private(set) var rootHasText = false

    private var stack: [Int] = []
    /// 各名称未闭合的个数，用来省去对整个栈的无效查找。
    private var openCounts: [String: Int] = [:]
    /// 各名称被自动闭合的个数，其后多出来的闭标签不算错误。
    private var impliedCloseCounts: [String: Int] = [:]

    init(_ input: String) {
        bytes = FormatterText.bytes(input)
    }

    mutating func parse() throws {
        while pos < bytes.count {
            if bytes[pos] == UInt8(ascii: "<"), pos + 1 < bytes.count {
                let next = bytes[pos + 1]
                if next == UInt8(ascii: "!") || next == UInt8(ascii: "?") {
                    readDeclaration()
                    continue
                }
                if next == UInt8(ascii: "/") {
                    try readClosingTag()
                    continue
                }
                if next.isASCIILetter {
                    try readStartTag()
                    continue
                }
            }
            readText()
        }
        while !stack.isEmpty { closeTop() }
    }

    // MARK: 节点

    private mutating func append(_ item: HTMLItem, isText: Bool = false, isBlank: Bool = false) {
        items.append(item)
        guard !isBlank else { return }
        if let top = stack.last {
            tags[top].hasContent = true
            if isText { tags[top].hasText = true }
        } else if isText {
            rootHasText = true
        }
    }

    private mutating func appendText(_ range: Range<Int>, kind: HTMLItem.Kind) {
        guard !range.isEmpty else { return }
        append(HTMLItem(kind: kind, range: range), isText: true, isBlank: bytes[range].allSatisfy { $0.isMarkupSpace })
    }

    private mutating func closeTop() {
        let tag = stack.removeLast()
        openCounts[tags[tag].lower, default: 1] -= 1
        items.append(HTMLItem(kind: .close, tag: tag))
    }

    private func isOpen(_ name: String) -> Bool { (openCounts[name] ?? 0) > 0 }

    private mutating func closeImplied(before name: String) {
        guard let closed = HTMLElementTable.impliedEnds[name], closed.contains(where: isOpen) else { return }
        var target: Int?
        // 限制查找层数：正常文档远小于此，超出的只会是刻意构造的输入。
        for index in stack.indices.reversed().prefix(256) {
            let lower = tags[stack[index]].lower
            if closed.contains(lower) {
                target = index
            } else if lower != "p", MarkupTokenizer.blockElements.contains(lower)
                        || MarkupTokenizer.inlineBlockElements.contains(lower) {
                break
            }
        }
        guard let target else { return }
        while stack.count > target {
            impliedCloseCounts[tags[stack[stack.count - 1]].lower, default: 0] += 1
            closeTop()
        }
    }

    // MARK: 各类片段

    /// 错误位置按字符计。
    private func malformed(at start: Int) -> HTMLToJSXError {
        .malformedTag(position: String(decoding: bytes[..<start], as: UTF8.self).count)
    }

    private mutating func skipSpaces() {
        while pos < bytes.count, bytes[pos].isMarkupSpace { pos += 1 }
    }

    private func startsWith(_ text: StaticString) -> Bool {
        let length = text.utf8CodeUnitCount
        return pos + length <= bytes.count && FormatterText.find(text, in: bytes, from: pos, to: pos + length) != nil
    }

    private mutating func readDeclaration() {
        if startsWith("<!--") {
            let start = pos + 4
            let end = FormatterText.find("-->", in: bytes, from: start)
            append(HTMLItem(kind: .comment, range: start..<(end ?? bytes.count)))
            pos = end.map { $0 + 3 } ?? bytes.count
        } else if startsWith("<![CDATA[") {
            let start = pos + 9
            let end = FormatterText.find("]]>", in: bytes, from: start)
            appendText(start..<(end ?? bytes.count), kind: .cdata)
            pos = end.map { $0 + 3 } ?? bytes.count
        } else {
            pos = FormatterText.find(">", in: bytes, from: pos).map { $0 + 1 } ?? bytes.count
        }
    }

    private mutating func readText() {
        let start = pos
        pos += 1
        while pos < bytes.count {
            if bytes[pos] == UInt8(ascii: "<"), pos + 1 < bytes.count {
                let next = bytes[pos + 1]
                if next == UInt8(ascii: "/") || next == UInt8(ascii: "!") || next == UInt8(ascii: "?") || next.isASCIILetter { break }
            }
            pos += 1
        }
        appendText(start..<pos, kind: .text)
    }

    private mutating func readTagName() -> String {
        let start = pos
        while pos < bytes.count, bytes[pos].isIdentifierPart || bytes[pos] == UInt8(ascii: "-")
                || bytes[pos] == UInt8(ascii: ":") || bytes[pos] == UInt8(ascii: ".") {
            pos += 1
        }
        return String(decoding: bytes[start..<pos], as: UTF8.self)
    }

    private mutating func readStartTag() throws {
        let start = pos
        pos += 1
        let sourceName = readTagName()
        let lower = sourceName.lowercased()
        let isUppercased = sourceName == sourceName.uppercased()
        let isKnown = MarkupTokenizer.blockElements.contains(lower) || HTMLElementTable.inline.contains(lower)
            || HTMLElementTable.svgNames[lower] != nil
        let isComponent = sourceName.first?.isUppercase == true && !(isUppercased && isKnown)
        let name = isComponent || !isKnown ? sourceName : HTMLElementTable.svgNames[lower] ?? lower

        var attributes: [HTMLAttribute] = []
        var seen: Set<String> = []
        var selfClosing = false
        while true {
            skipSpaces()
            guard pos < bytes.count else { throw malformed(at: start) }
            if bytes[pos] == UInt8(ascii: ">") {
                pos += 1
                break
            }
            if bytes[pos] == UInt8(ascii: "/") {
                pos += 1
                if pos < bytes.count, bytes[pos] == UInt8(ascii: ">") {
                    pos += 1
                    selfClosing = true
                    break
                }
                continue
            }
            let attribute = try readAttribute(tagStart: start)
            // 重复的属性以第一个为准；JSX 中则是最后一个生效。
            if seen.insert(isComponent ? attribute.name : attribute.name.lowercased()).inserted {
                attributes.append(attribute)
            }
        }

        if !isComponent { closeImplied(before: lower) }
        let index = tags.count
        tags.append(HTMLTag(name: name, lower: lower, isComponent: isComponent, attributes: attributes))
        if selfClosing || (!isComponent && MarkupTokenizer.voidElements.contains(lower)) {
            append(HTMLItem(kind: .void, tag: index))
        } else if !isComponent, HTMLElementTable.raw.contains(lower) {
            append(HTMLItem(kind: .raw, tag: index, range: readRawContent(lower)))
        } else {
            append(HTMLItem(kind: .open, tag: index))
            stack.append(index)
            openCounts[lower, default: 0] += 1
        }
    }

    private mutating func readAttribute(tagStart: Int) throws -> HTMLAttribute {
        let nameStart = pos
        while pos < bytes.count, !bytes[pos].isMarkupSpace, bytes[pos] != UInt8(ascii: "="),
              bytes[pos] != UInt8(ascii: ">"), bytes[pos] != UInt8(ascii: "/") {
            pos += 1
        }
        guard pos > nameStart else { throw malformed(at: tagStart) }
        let name = String(decoding: bytes[nameStart..<pos], as: UTF8.self)
        skipSpaces()
        guard pos < bytes.count, bytes[pos] == UInt8(ascii: "=") else { return HTMLAttribute(name: name, value: nil) }
        pos += 1
        skipSpaces()
        guard pos < bytes.count else { throw malformed(at: tagStart) }

        let quote = bytes[pos]
        let isQuoted = quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'")
        if isQuoted { pos += 1 }
        let valueStart = pos
        while pos < bytes.count, isQuoted ? bytes[pos] != quote : !bytes[pos].isMarkupSpace && bytes[pos] != UInt8(ascii: ">") {
            pos += 1
        }
        let value = String(decoding: bytes[valueStart..<pos], as: UTF8.self)
        if isQuoted {
            guard pos < bytes.count else { throw malformed(at: tagStart) }
            pos += 1
        }
        return HTMLAttribute(name: name, value: value)
    }

    private mutating func readClosingTag() throws {
        let start = pos
        pos += 2
        skipSpaces()
        let name = readTagName()
        skipSpaces()
        guard !name.isEmpty, pos < bytes.count, bytes[pos] == UInt8(ascii: ">") else { throw malformed(at: start) }
        pos += 1
        let lower = name.lowercased()
        if MarkupTokenizer.voidElements.contains(lower) { return }
        guard isOpen(lower), let index = stack.lastIndex(where: { tags[$0].lower == lower }) else {
            if let count = impliedCloseCounts[lower], count > 0 {
                impliedCloseCounts[lower] = count - 1
                return
            }
            throw HTMLToJSXError.unexpectedClosingTag(name)
        }
        while stack.count > index { closeTop() }
    }

    private mutating func readRawContent(_ name: String) -> Range<Int> {
        let start = pos
        let target = Array(name.utf8)
        var search = pos
        while let hit = FormatterText.find("</", in: bytes, from: search) {
            let nameEnd = hit + 2 + target.count
            if nameEnd <= bytes.count, bytes[(hit + 2)..<nameEnd].elementsEqual(target, by: { $0.asciiLowercased == $1 }),
               nameEnd == bytes.count || bytes[nameEnd].isMarkupSpace || bytes[nameEnd] == UInt8(ascii: "/")
                || bytes[nameEnd] == UInt8(ascii: ">") {
                pos = FormatterText.find(">", in: bytes, from: nameEnd).map { $0 + 1 } ?? bytes.count
                return start..<hit
            }
            search = hit + 2
        }
        pos = bytes.count
        return start..<bytes.count
    }
}
