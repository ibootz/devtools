import Foundation

/// HTML 转 JSX 的选项。
struct HTMLToJSXOptions: Equatable {
    /// 每级缩进使用的字符串，默认两个空格。
    var indent: String

    init(indent: String = "  ") {
        self.indent = indent
    }
}

/// HTML 转 JSX 时可能抛出的错误。
enum HTMLToJSXError: LocalizedError, Equatable {
    case emptyInput
    case malformedTag(position: Int)
    case unexpectedClosingTag(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "输入为空，请提供 HTML 内容。"
        case .malformedTag(let position):
            return "HTML 标签格式错误（位置 \(position)）：标签未正确闭合。"
        case .unexpectedClosingTag(let name):
            return "多余的闭合标签 </\(name)>：没有对应的开始标签。"
        }
    }
}

// MARK: - 内部 AST

private enum HTMLNode {
    case element(HTMLTag)
    case text(String)
    case comment(String)
}

private struct HTMLTag {
    var name: String
    var attributes: [HTMLAttribute]
    var children: [HTMLNode]
    var selfClosing: Bool
}

private struct HTMLAttribute {
    var name: String
    var value: String?
}

// MARK: - 解析器

private struct HTMLParser {
    let chars: [Character]
    var pos = 0

    /// HTML 空元素（void elements），JSX 中必须自闭合。
    static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input",
        "link", "meta", "param", "source", "track", "wbr",
    ]

    /// 内容按原始文本处理、不解析内部标签的元素。
    static let rawTextElements: Set<String> = ["script", "style", "textarea", "title"]

    init(chars: [Character]) {
        self.chars = chars
    }

    mutating func parse() throws -> [HTMLNode] {
        var roots: [HTMLNode] = []
        var stack: [HTMLTag] = []

        while pos < chars.count {
            let ch = chars[pos]
            if ch == "<" {
                if matches("<!--") {
                    let comment = readComment()
                    append(.comment(comment), roots: &roots, stack: &stack)
                    continue
                }
                if matches("<![CDATA[") {
                    let text = readCDATA()
                    append(.text(text), roots: &roots, stack: &stack)
                    continue
                }
                if matches("<!") || matches("<?") {
                    skipDeclaration()
                    continue
                }
                if matches("</") {
                    try readClosingTag(roots: &roots, stack: &stack)
                    continue
                }
                if pos + 1 < chars.count, chars[pos + 1].isLetter {
                    let tag = try readStartTag()
                    let lower = tag.name.lowercased()
                    if tag.selfClosing || Self.voidElements.contains(lower) {
                        append(.element(tag), roots: &roots, stack: &stack)
                    } else if Self.rawTextElements.contains(lower) {
                        let finished = readRawTextElement(tag)
                        append(.element(finished), roots: &roots, stack: &stack)
                    } else {
                        stack.append(tag)
                    }
                    continue
                }
            }
            let text = readText()
            if !text.isEmpty {
                append(.text(text), roots: &roots, stack: &stack)
            }
        }

        // 未闭合的标签在输入结束时自动闭合
        while let child = stack.popLast() {
            if stack.isEmpty {
                roots.append(.element(child))
            } else {
                stack[stack.count - 1].children.append(.element(child))
            }
        }
        return roots
    }

    // MARK: 基础工具

    private mutating func append(_ node: HTMLNode, roots: inout [HTMLNode], stack: inout [HTMLTag]) {
        if stack.isEmpty {
            roots.append(node)
        } else {
            stack[stack.count - 1].children.append(node)
        }
    }

    private func matches(_ literal: String) -> Bool {
        let target = Array(literal)
        guard pos + target.count <= chars.count else { return false }
        for offset in 0..<target.count where chars[pos + offset] != target[offset] {
            return false
        }
        return true
    }

    private mutating func skipWhitespace() {
        while pos < chars.count, chars[pos].isWhitespace {
            pos += 1
        }
    }

    static func isTagNameChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "-" || c == ":" || c == "_" || c == "."
    }

    // MARK: 各类片段

    private mutating func readComment() -> String {
        pos += 4 // <!--
        var content = ""
        while pos < chars.count {
            if matches("-->") {
                pos += 3
                return content
            }
            content.append(chars[pos])
            pos += 1
        }
        return content
    }

    private mutating func readCDATA() -> String {
        pos += 9 // <![CDATA[
        var content = ""
        while pos < chars.count {
            if matches("]]>") {
                pos += 3
                return content
            }
            content.append(chars[pos])
            pos += 1
        }
        return content
    }

    private mutating func skipDeclaration() {
        while pos < chars.count {
            let c = chars[pos]
            pos += 1
            if c == ">" { return }
        }
    }

    private mutating func readText() -> String {
        var out = ""
        while pos < chars.count {
            let c = chars[pos]
            if c == "<" && isMarkupStart(at: pos) {
                break
            }
            out.append(c)
            pos += 1
        }
        return out
    }

    private func isMarkupStart(at index: Int) -> Bool {
        guard index + 1 < chars.count else { return false }
        let next = chars[index + 1]
        if next == "/" || next == "!" || next == "?" { return true }
        return next.isLetter
    }

    private mutating func readStartTag() throws -> HTMLTag {
        let start = pos
        pos += 1 // <
        var name = ""
        while pos < chars.count, Self.isTagNameChar(chars[pos]) {
            name.append(chars[pos])
            pos += 1
        }
        var attrs: [HTMLAttribute] = []
        var selfClosing = false

        while true {
            skipWhitespace()
            guard pos < chars.count else {
                throw HTMLToJSXError.malformedTag(position: start)
            }
            let c = chars[pos]
            if c == ">" {
                pos += 1
                break
            }
            if c == "/" {
                if pos + 1 < chars.count, chars[pos + 1] == ">" {
                    pos += 2
                    selfClosing = true
                    break
                }
                pos += 1
                continue
            }
            // 属性名
            let nameStart = pos
            while pos < chars.count {
                let cc = chars[pos]
                if cc.isWhitespace || cc == "=" || cc == ">" || cc == "/" { break }
                pos += 1
            }
            guard pos > nameStart else {
                throw HTMLToJSXError.malformedTag(position: start)
            }
            let attrName = String(chars[nameStart..<pos])
            skipWhitespace()

            var value: String?
            if pos < chars.count, chars[pos] == "=" {
                pos += 1
                skipWhitespace()
                guard pos < chars.count else {
                    throw HTMLToJSXError.malformedTag(position: start)
                }
                let quote = chars[pos]
                if quote == "\"" || quote == "'" {
                    pos += 1
                    let valueStart = pos
                    while pos < chars.count, chars[pos] != quote {
                        pos += 1
                    }
                    guard pos < chars.count else {
                        throw HTMLToJSXError.malformedTag(position: start)
                    }
                    value = String(chars[valueStart..<pos])
                    pos += 1
                } else {
                    let valueStart = pos
                    while pos < chars.count, !chars[pos].isWhitespace, chars[pos] != ">" {
                        pos += 1
                    }
                    value = String(chars[valueStart..<pos])
                }
            }
            attrs.append(HTMLAttribute(name: attrName, value: value))
        }
        return HTMLTag(name: name, attributes: attrs, children: [], selfClosing: selfClosing)
    }

    private mutating func readClosingTag(roots: inout [HTMLNode], stack: inout [HTMLTag]) throws {
        let start = pos
        pos += 2 // </
        skipWhitespace()
        var name = ""
        while pos < chars.count, Self.isTagNameChar(chars[pos]) {
            name.append(chars[pos])
            pos += 1
        }
        skipWhitespace()
        guard !name.isEmpty, pos < chars.count, chars[pos] == ">" else {
            throw HTMLToJSXError.malformedTag(position: start)
        }
        pos += 1
        let lower = name.lowercased()
        if Self.voidElements.contains(lower) {
            return
        }
        guard let index = stack.lastIndex(where: { $0.name.lowercased() == lower }) else {
            throw HTMLToJSXError.unexpectedClosingTag(name)
        }
        while stack.count > index + 1 {
            let child = stack.removeLast()
            stack[stack.count - 1].children.append(.element(child))
        }
        let closed = stack.removeLast()
        if stack.isEmpty {
            roots.append(.element(closed))
        } else {
            stack[stack.count - 1].children.append(.element(closed))
        }
    }

    private mutating func readRawTextElement(_ tag: HTMLTag) -> HTMLTag {
        let closing = "</" + tag.name.lowercased()
        let restStart = pos
        let rest = String(chars[restStart...])
        var contentEnd = chars.count
        var afterClose = chars.count
        if let range = rest.range(of: closing, options: [.caseInsensitive]) {
            let offset = rest.distance(from: rest.startIndex, to: range.lowerBound)
            contentEnd = restStart + offset
            var p = contentEnd + closing.count
            while p < chars.count, chars[p] != ">" {
                p += 1
            }
            afterClose = min(p + 1, chars.count)
        }
        let content = String(chars[restStart..<contentEnd])
        pos = afterClose
        var finished = tag
        if !content.isEmpty {
            finished.children = [.text(content)]
        }
        return finished
    }
}

// MARK: - 转换逻辑

enum HTMLToJSXLogic {

    /// 把 HTML 字符串转换为 JSX 字符串。
    static func convert(_ html: String, options: HTMLToJSXOptions = HTMLToJSXOptions()) throws -> String {
        guard !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HTMLToJSXError.emptyInput
        }
        var parser = HTMLParser(chars: Array(html))
        let nodes = try parser.parse()
        let meaningful = nodes.filter { !isWhitespaceOnly($0) }
        guard !meaningful.isEmpty else { return "" }
        return meaningful
            .map { renderBlock($0, level: 0, indent: options.indent) }
            .joined(separator: "\n")
    }

    // MARK: 属性映射表

    private static let attributeMap: [String: String] = [
        "class": "className",
        "for": "htmlFor",
        "tabindex": "tabIndex",
        "readonly": "readOnly",
        "maxlength": "maxLength",
        "minlength": "minLength",
        "colspan": "colSpan",
        "rowspan": "rowSpan",
        "contenteditable": "contentEditable",
        "crossorigin": "crossOrigin",
        "autocomplete": "autoComplete",
        "autofocus": "autoFocus",
        "autoplay": "autoPlay",
        "srcset": "srcSet",
        "datetime": "dateTime",
        "enctype": "encType",
        "formaction": "formAction",
        "formenctype": "formEncType",
        "formmethod": "formMethod",
        "formnovalidate": "formNoValidate",
        "formtarget": "formTarget",
        "novalidate": "noValidate",
        "spellcheck": "spellCheck",
        "srcdoc": "srcDoc",
        "usemap": "useMap",
        "accesskey": "accessKey",
        "allowfullscreen": "allowFullScreen",
        "frameborder": "frameBorder",
        "marginheight": "marginHeight",
        "marginwidth": "marginWidth",
        "cellpadding": "cellPadding",
        "cellspacing": "cellSpacing",
        "charset": "charSet",
        "http-equiv": "httpEquiv",
        "accept-charset": "acceptCharset",
        "itemscope": "itemScope",
        "itemtype": "itemType",
        "itemprop": "itemProp",
        "itemid": "itemID",
        "itemref": "itemRef",
        "xlink:href": "xlinkHref",
        "xml:lang": "xmlLang",
        "xml:space": "xmlSpace",
        "viewbox": "viewBox",
        "preserveaspectratio": "preserveAspectRatio",
        "stroke-width": "strokeWidth",
        "stroke-linecap": "strokeLinecap",
        "stroke-linejoin": "strokeLinejoin",
        "stroke-dasharray": "strokeDasharray",
        "stroke-dashoffset": "strokeDashoffset",
        "stroke-miterlimit": "strokeMiterlimit",
        "stroke-opacity": "strokeOpacity",
        "fill-rule": "fillRule",
        "fill-opacity": "fillOpacity",
        "clip-path": "clipPath",
        "clip-rule": "clipRule",
        "stop-color": "stopColor",
        "stop-opacity": "stopOpacity",
        "text-anchor": "textAnchor",
        "dominant-baseline": "dominantBaseline",
        "font-family": "fontFamily",
        "font-size": "fontSize",
        "font-weight": "fontWeight",
        "font-style": "fontStyle",
        // 事件
        "onclick": "onClick",
        "ondblclick": "onDoubleClick",
        "onchange": "onChange",
        "oninput": "onInput",
        "onsubmit": "onSubmit",
        "onreset": "onReset",
        "onfocus": "onFocus",
        "onblur": "onBlur",
        "onkeydown": "onKeyDown",
        "onkeyup": "onKeyUp",
        "onkeypress": "onKeyPress",
        "onmousedown": "onMouseDown",
        "onmouseup": "onMouseUp",
        "onmousemove": "onMouseMove",
        "onmouseover": "onMouseOver",
        "onmouseout": "onMouseOut",
        "onmouseenter": "onMouseEnter",
        "onmouseleave": "onMouseLeave",
        "onscroll": "onScroll",
        "onload": "onLoad",
        "onerror": "onError",
        "oncontextmenu": "onContextMenu",
        "onwheel": "onWheel",
        "ondrop": "onDrop",
        "ondragover": "onDragOver",
        "ondragenter": "onDragEnter",
        "ondragleave": "onDragLeave",
        "ondragend": "onDragEnd",
        "ontouchstart": "onTouchStart",
        "ontouchmove": "onTouchMove",
        "ontouchend": "onTouchEnd",
        "onpointerdown": "onPointerDown",
        "onpointerup": "onPointerUp",
        "onpointermove": "onPointerMove",
        "oncopy": "onCopy",
        "oncut": "onCut",
        "onpaste": "onPaste",
        "onplay": "onPlay",
        "onpause": "onPause",
        "onended": "onEnded",
    ]

    /// HTML 布尔属性：存在即为 true，JSX 中输出简写形式。
    private static let booleanAttributes: Set<String> = [
        "disabled", "checked", "readonly", "selected", "autofocus", "required", "hidden",
        "multiple", "open", "reversed", "novalidate", "controls", "autoplay", "loop",
        "muted", "playsinline", "defer", "async", "ismap", "default", "allowfullscreen",
        "itemscope", "nomodule", "formnovalidate", "inert",
    ]

    /// 值可为 "true"/"false" 的属性：在 JSX 中转换为布尔表达式。
    private static let booleanValueAttributes: Set<String> = [
        "contenteditable", "draggable", "spellcheck", "translate",
    ]

    // MARK: 命名转换

    /// 把 HTML 属性名映射为 JSX 属性名。
    static func mapAttributeName(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.hasPrefix("data-") || lower.hasPrefix("aria-") {
            return name
        }
        if let mapped = attributeMap[lower] {
            return mapped
        }
        if name.contains("-") || name.contains(":") {
            return camelize(name)
        }
        return name
    }

    private static func camelize(_ name: String) -> String {
        let parts = name.split(whereSeparator: { $0 == "-" || $0 == ":" }).map(String.init)
        guard let first = parts.first else { return name }
        var result = first
        for part in parts.dropFirst() where !part.isEmpty {
            result += part.prefix(1).uppercased() + part.dropFirst()
        }
        return result
    }

    // MARK: 渲染

    private static func isWhitespaceOnly(_ node: HTMLNode) -> Bool {
        if case .text(let text) = node {
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return false
    }

    private static func renderBlock(_ node: HTMLNode, level: Int, indent: String) -> String {
        let pad = String(repeating: indent, count: level)
        switch node {
        case .text(let text):
            let trimmed = escapeText(normalizeInlineText(text)).trimmingCharacters(in: .whitespaces)
            return pad + trimmed
        case .comment(let comment):
            return pad + renderComment(comment)
        case .element(let tag):
            let attrs = renderAttributes(tag.attributes)
            let open = "<\(tag.name)\(attrs)"
            let isVoid = tag.selfClosing || HTMLParser.voidElements.contains(tag.name.lowercased())
            let meaningful = tag.children.filter { !isWhitespaceOnly($0) }
            if isVoid {
                return pad + open + " />"
            }
            if meaningful.isEmpty {
                return pad + open + "></\(tag.name)>"
            }
            let hasText = meaningful.contains { node in
                if case .text = node { return true }
                return false
            }
            if hasText {
                return pad + renderInlineElement(tag)
            }
            let inner = meaningful
                .map { renderBlock($0, level: level + 1, indent: indent) }
                .joined(separator: "\n")
            return pad + open + ">\n" + inner + "\n" + pad + "</\(tag.name)>"
        }
    }

    private static func renderInline(_ node: HTMLNode) -> String {
        switch node {
        case .text(let text):
            return escapeText(normalizeInlineText(text))
        case .comment(let comment):
            return renderComment(comment)
        case .element(let tag):
            return renderInlineElement(tag)
        }
    }

    private static func renderInlineElement(_ tag: HTMLTag) -> String {
        let attrs = renderAttributes(tag.attributes)
        let isVoid = tag.selfClosing || HTMLParser.voidElements.contains(tag.name.lowercased())
        if isVoid {
            return "<\(tag.name)\(attrs) />"
        }
        let innerRaw = tag.children.map { renderInline($0) }.joined()
        let inner = innerRaw.trimmingCharacters(in: .whitespaces)
        return "<\(tag.name)\(attrs)>\(inner)</\(tag.name)>"
    }

    private static func normalizeInlineText(_ text: String) -> String {
        var out = ""
        var lastWasSpace = false
        for ch in text {
            if ch.isWhitespace {
                if !lastWasSpace {
                    out.append(" ")
                }
                lastWasSpace = true
            } else {
                out.append(ch)
                lastWasSpace = false
            }
        }
        return out
    }

    private static func escapeText(_ text: String) -> String {
        var out = ""
        for ch in text {
            switch ch {
            case "<": out += "&lt;"
            case "{": out += "&#123;"
            case "}": out += "&#125;"
            default: out.append(ch)
            }
        }
        return out
    }

    private static func renderComment(_ raw: String) -> String {
        let text = raw
            .replacingOccurrences(of: "*/", with: "* /")
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return text.isEmpty ? "{/* */}" : "{/* \(text) */}"
    }

    // MARK: 属性渲染

    private static func renderAttributes(_ attrs: [HTMLAttribute]) -> String {
        guard !attrs.isEmpty else { return "" }
        return " " + attrs.map(renderAttribute).joined(separator: " ")
    }

    private static func renderAttribute(_ attr: HTMLAttribute) -> String {
        let lower = attr.name.lowercased()
        let mapped = mapAttributeName(attr.name)

        if lower == "style" {
            // 先解码再拆声明，否则实体里的 `;` 会被当成声明分隔符
            let body = styleObject(HTMLEncodeLogic.decode(attr.value ?? ""))
            return body.isEmpty ? "style={{}}" : "style={{ \(body) }}"
        }
        if booleanAttributes.contains(lower) {
            return mapped
        }
        if booleanValueAttributes.contains(lower), let value = attr.value {
            let trimmed = value.trimmingCharacters(in: .whitespaces).lowercased()
            if trimmed == "true" { return "\(mapped)={true}" }
            if trimmed == "false" { return "\(mapped)={false}" }
        }
        guard let value = attr.value else {
            return mapped
        }
        return "\(mapped)=\"\(escapeAttributeValue(value))\""
    }

    private static func escapeAttributeValue(_ value: String) -> String {
        var out = ""
        for ch in value {
            switch ch {
            case "\"": out += "&quot;"
            case "\n": out += "&#10;"
            case "\r": break
            default: out.append(ch)
            }
        }
        return out
    }

    // MARK: style → JSX 对象

    /// 把 CSS 内联样式文本转换为 JSX 对象字面量内部的声明列表。
    static func styleObject(_ css: String) -> String {
        var declarations: [String] = []
        var current = ""
        var depth = 0
        var quote: Character?
        for ch in css {
            if let q = quote {
                current.append(ch)
                if ch == q { quote = nil }
                continue
            }
            if ch == "\"" || ch == "'" {
                quote = ch
                current.append(ch)
                continue
            }
            if ch == "(" {
                depth += 1
                current.append(ch)
                continue
            }
            if ch == ")" {
                depth = max(0, depth - 1)
                current.append(ch)
                continue
            }
            if ch == ";" && depth == 0 {
                declarations.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            declarations.append(current)
        }

        var pairs: [String] = []
        for declaration in declarations {
            guard let colon = declaration.firstIndex(of: ":") else { continue }
            let property = declaration[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = declaration[declaration.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if property.isEmpty || value.isEmpty { continue }
            pairs.append("\(reactStyleKey(property)): \(jsString(value))")
        }
        return pairs.joined(separator: ", ")
    }

    private static func reactStyleKey(_ property: String) -> String {
        if property.hasPrefix("--") {
            return jsString(property)
        }
        let lower = property.lowercased()
        let prefixes: [(String, String)] = [
            ("-webkit-", "Webkit"),
            ("-moz-", "Moz"),
            ("-ms-", "ms"),
            ("-o-", "O"),
        ]
        for (prefix, replacement) in prefixes where lower.hasPrefix(prefix) {
            let rest = camelize(String(property.dropFirst(prefix.count)))
            guard let first = rest.first else { return replacement }
            return replacement + String(first).uppercased() + rest.dropFirst()
        }
        return camelize(property)
    }

    static func jsString(_ value: String) -> String {
        var out = "\""
        for ch in value {
            switch ch {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default: out.append(ch)
            }
        }
        return out + "\""
    }
}
