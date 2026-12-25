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

// MARK: - 打印

private struct JSXPrinter {

    /// 空白在当前位置的作用，规则同 CSS 的空白折叠。
    private enum Flow {
        /// 行首或块边界，空白不显示。
        case edge
        /// 前面刚输出过空白，再来的空白并入其中。
        case space
        case content
    }

    private let bytes: [UInt8]
    private let items: [HTMLItem]
    private let tags: [HTMLTag]
    private let rootHasText: Bool
    /// 某项之后、下一个块边界之前是否还有行内内容。
    private let isFollowedByContent: [Bool]

    private var out: FormatterOutput
    private var flow = Flow.edge
    /// 大于 0 时整棵子树排在同一行，值为子树内未闭合的层数。
    private var inlineDepth = 0
    /// 大于 0 时位于 `pre` 内，空白逐字保留。
    private var preformattedDepth = 0
    /// 根层级的上一项是行内内容。
    private var previousRootIsInline = false
    private var depth = 0

    init(_ parser: HTMLParser, indent: String) {
        bytes = parser.bytes
        items = parser.items
        tags = parser.tags
        rootHasText = parser.rootHasText
        isFollowedByContent = JSXPrinter.contentAhead(parser)
        out = FormatterOutput(unit: indent, capacity: parser.bytes.count + parser.bytes.count / 4)
    }

    mutating func run() -> String {
        for (index, item) in items.enumerated() {
            switch item.kind {
            case .text, .cdata: printText(item, at: index)
            case .comment:
                beginChild(isInline: previousRootIsInline)
                out.write(text: JSXPrinter.comment(String(decoding: bytes[item.range], as: UTF8.self)))
            case .void:
                beginChild(isInline: isInline(item.tag))
                writeOpening(item.tag)
                out.write(" />")
                passed(item.tag, isEmpty: true)
            case .raw:
                beginChild(isInline: isInline(item.tag))
                printRaw(item)
                passed(item.tag, isEmpty: true)
            case .open: printOpen(item)
            case .close: printClose(item)
            }
        }
        return out.finish()
    }

    // MARK: 元素的显示方式

    private func isInline(_ tag: Int) -> Bool { JSXPrinter.isInline(tags[tag]) }

    private static func isInline(_ tag: HTMLTag) -> Bool {
        tag.isComponent || !MarkupTokenizer.blockElements.contains(tag.lower)
    }

    private static func isTransparent(_ tag: HTMLTag) -> Bool {
        !tag.isComponent && HTMLElementTable.transparent.contains(tag.lower)
    }

    /// 对外是行内内容、内部自成一块。
    private static func isInlineBlock(_ tag: HTMLTag) -> Bool {
        !tag.isComponent && MarkupTokenizer.inlineBlockElements.contains(tag.lower)
    }

    private static func contentAhead(_ parser: HTMLParser) -> [Bool] {
        var result = [Bool](repeating: false, count: parser.items.count)
        var hasContent = false
        for index in parser.items.indices.reversed() {
            result[index] = hasContent
            let item = parser.items[index]
            switch item.kind {
            case .comment: break
            case .text, .cdata:
                if parser.bytes[item.range].contains(where: { !$0.isMarkupSpace }) { hasContent = true }
            case .open, .close, .void, .raw:
                let tag = parser.tags[item.tag]
                if isTransparent(tag) { continue }
                if !isInline(tag) {
                    hasContent = false
                } else if item.kind == .close {
                    if isInlineBlock(tag) { hasContent = false }
                } else {
                    hasContent = true
                }
            }
        }
        return result
    }

    /// 越过一个元素的边界后更新空白状态。
    private mutating func passed(_ tag: Int, isEmpty: Bool) {
        if JSXPrinter.isTransparent(tags[tag]) { return }
        flow = isInline(tag) ? .content : .edge
    }

    // MARK: 换行

    /// 开始输出一个子节点；父元素逐行排列子节点时先换行。
    private mutating func beginChild(isInline: Bool) {
        defer { if depth == 0 { previousRootIsInline = isInline } }
        guard inlineDepth == 0, preformattedDepth == 0 else { return }
        if depth == 0, rootHasText, isInline, previousRootIsInline { return }
        out.newline()
    }

    private mutating func printOpen(_ item: HTMLItem) {
        let tag = tags[item.tag]
        let inline = isInline(item.tag)
        beginChild(isInline: inline)
        writeOpening(item.tag)
        out.write(">")

        let sharesRootLine = depth == 0 && rootHasText && inline
        depth += 1
        if preformattedDepth > 0 || (!tag.isComponent && tag.lower == "pre") {
            preformattedDepth += 1
        } else if inlineDepth > 0 || tag.hasText || !tag.hasContent || sharesRootLine {
            inlineDepth += 1
        } else {
            out.indent += 1
        }
        if JSXPrinter.isTransparent(tag) { return }
        if !inline || JSXPrinter.isInlineBlock(tag) { flow = .edge }
    }

    private mutating func printClose(_ item: HTMLItem) {
        depth -= 1
        if preformattedDepth > 0 {
            preformattedDepth -= 1
        } else if inlineDepth > 0 {
            inlineDepth -= 1
        } else {
            out.indent -= 1
            out.newline()
        }
        out.write("</")
        out.write(text: tags[item.tag].name)
        out.write(">")
        let tag = tags[item.tag]
        if JSXPrinter.isTransparent(tag) { return }
        if !isInline(item.tag) {
            flow = .edge
        } else if flow == .edge || JSXPrinter.isInlineBlock(tag) {
            flow = .content
        }
    }

    // MARK: 文字

    private mutating func printText(_ item: HTMLItem, at index: Int) {
        let source = bytes[item.range]
        if preformattedDepth > 0 {
            printPreformatted(item, at: index)
            return
        }
        if source.allSatisfy({ $0.isMarkupSpace }) {
            guard flow == .content, isFollowedByContent[index] else { return }
            flow = .space
            if inlineDepth > 0 || (depth == 0 && rootHasText) {
                out.write(" ")
            } else {
                // JSX 丢弃含换行的空白，元素之间会显示的空格要写成表达式。
                out.write("{\" \"}")
            }
            return
        }

        beginChild(isInline: true)
        var start = source.startIndex
        while start < source.endIndex {
            if source[start].isMarkupSpace {
                var end = start
                while end < source.endIndex, source[end].isMarkupSpace { end += 1 }
                if flow == .content, end < source.endIndex || isFollowedByContent[index] {
                    out.write(" ")
                    flow = .space
                }
                start = end
            } else {
                var end = start
                while end < source.endIndex, !source[end].isMarkupSpace { end += 1 }
                writeEscaped(source[start..<end], isCDATA: item.kind == .cdata)
                flow = .content
                start = end
            }
        }
    }

    /// JSX 会删去文字中的换行与行首缩进，`pre` 里含换行的文字改用字符串表达式。
    private mutating func printPreformatted(_ item: HTMLItem, at index: Int) {
        flow = .content
        var source = bytes[item.range]
        if index > 0, items[index - 1].kind == .open { source = JSXPrinter.droppingFirstLineBreak(source) }
        if source.contains(where: { $0.isLineBreak || $0 == 0x09 }) {
            let text = String(decoding: source, as: UTF8.self)
            out.write("{")
            out.write(text: HTMLToJSXLogic.jsString(
                item.kind == .cdata ? JSXPrinter.unifyingLineBreaks(text) : JSXPrinter.decoded(text)))
            out.write("}")
        } else {
            writeEscaped(source, isCDATA: item.kind == .cdata)
        }
    }

    /// `pre` 与 `textarea` 开标签后的第一个换行不属于内容（HTML 标准 §13.1.2.5）。
    private static func droppingFirstLineBreak(_ source: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        if source.first == 0x0A { return source.dropFirst() }
        guard source.first == 0x0D else { return source }
        return source.dropFirst(source.dropFirst().first == 0x0A ? 2 : 1)
    }

    private static func unifyingLineBreaks(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    private static func decoded(_ text: String) -> String {
        let terminated = terminatingEntities(Array(unifyingLineBreaks(text).utf8)[...], inAttribute: false)
        return HTMLEncodeLogic.decode(String(decoding: terminated, as: UTF8.self))
    }

    private mutating func writeEscaped(_ source: ArraySlice<UInt8>, isCDATA: Bool) {
        let source = isCDATA ? source : JSXPrinter.terminatingEntities(source, inAttribute: false)
        var start = source.startIndex
        for index in source.indices {
            let replacement: StaticString
            switch source[index] {
            case UInt8(ascii: "<"): replacement = "&lt;"
            case UInt8(ascii: ">"): replacement = "&gt;"
            case UInt8(ascii: "{"): replacement = "&#123;"
            case UInt8(ascii: "}"): replacement = "&#125;"
            case UInt8(ascii: "&") where isCDATA: replacement = "&amp;"
            default: continue
            }
            if start < index { out.write(source[start..<index]) }
            out.write(replacement)
            start = index + 1
        }
        if start < source.endIndex { out.write(source[start...]) }
    }

    /// HTML 允许省略分号的命名实体，即 Latin-1 范围内的那些。
    private static let entitiesWithoutSemicolon: Set<String> = {
        var names: Set<String> = ["AMP", "LT", "GT", "QUOT", "COPY", "REG"]
        for (name, value) in HTMLEncodeLogic.namedEntities where name != "apos" {
            if let scalar = value.unicodeScalars.first, scalar.value <= 0xFF { names.insert(name) }
        }
        return names
    }()

    /// HTML 把 `&#128;`～`&#159;` 按 Windows-1252 解释，JSX 则当成不可见的控制字符。
    private static func windows1252Character(_ body: ArraySlice<UInt8>) -> String? {
        let digits = String(decoding: body.dropFirst(), as: UTF8.self).lowercased()
        let value = digits.hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        guard let value, (0x80...0x9F).contains(value) else { return nil }
        return String(data: Data([UInt8(value)]), encoding: .windowsCP1252)
    }

    /// 给省略了分号的实体补上分号，JSX 只认带分号的写法。
    private static func terminatingEntities(_ source: ArraySlice<UInt8>, inAttribute: Bool) -> ArraySlice<UInt8> {
        guard source.contains(UInt8(ascii: "&")) else { return source }
        var result: [UInt8] = []
        result.reserveCapacity(source.count + 8)
        var index = source.startIndex
        while index < source.endIndex {
            guard source[index] == UInt8(ascii: "&") else {
                result.append(source[index])
                index += 1
                continue
            }
            let nameStart = index + 1
            var end = nameStart
            let isNumeric = nameStart < source.endIndex && source[nameStart] == UInt8(ascii: "#")
            if isNumeric { end += 1 }
            while end < source.endIndex, source[end].isASCIILetter || source[end].isASCIIDigit { end += 1 }
            let isTerminated = end < source.endIndex && source[end] == UInt8(ascii: ";")
            var length = isTerminated ? nil : isNumeric ? numericLength(source[nameStart..<end])
                : namedLength(source[nameStart..<end])
            if !isNumeric, inAttribute, let found = length,
               nameStart + found < end || (end < source.endIndex && source[end] == UInt8(ascii: "=")) {
                length = nil
            }
            let bodyEnd = length.map { nameStart + $0 } ?? end
            if isNumeric, isTerminated || length != nil, let character = windows1252Character(source[nameStart..<bodyEnd]) {
                result.append(contentsOf: character.utf8)
                index = isTerminated ? end + 1 : bodyEnd
                continue
            }
            result.append(contentsOf: source[index..<(length.map { nameStart + $0 } ?? end)])
            if let length {
                result.append(UInt8(ascii: ";"))
                index = nameStart + length
            } else {
                index = end
            }
        }
        return result[...]
    }

    private static func namedLength(_ body: ArraySlice<UInt8>) -> Int? {
        for length in stride(from: min(6, body.count), to: 1, by: -1)
        where entitiesWithoutSemicolon.contains(String(decoding: body.prefix(length), as: UTF8.self)) {
            return length
        }
        return nil
    }

    private static func numericLength(_ body: ArraySlice<UInt8>) -> Int? {
        let digits = body.dropFirst()
        let isHex = digits.first.map { $0 | 0x20 == UInt8(ascii: "x") } == true
        let count = (isHex ? digits.dropFirst() : digits).prefix { byte in
            byte.isASCIIDigit || (isHex && (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(byte | 0x20))
        }.count
        return count == 0 ? nil : count + (isHex ? 2 : 1)
    }

    // MARK: 原始文本元素

    private mutating func printRaw(_ item: HTMLItem) {
        let tag = tags[item.tag]
        let content = tag.lower == "textarea" ? JSXPrinter.droppingFirstLineBreak(bytes[item.range]) : bytes[item.range]
        let isBlank = content.allSatisfy { $0.isMarkupSpace }
        writeOpening(item.tag, textareaContent: tag.lower == "textarea" && !content.isEmpty ? content : nil)

        switch tag.lower {
        case "script", "style":
            guard !isBlank else { break }
            // React 会转义写在子节点里的代码，服务端渲染后 `>`、`&` 就变了样。
            out.write(" dangerouslySetInnerHTML={{ __html: ")
            let code = String(decoding: content, as: UTF8.self)
            out.write(text: content.contains { $0.isLineBreak }
                ? JSXPrinter.templateLiteral(code) : HTMLToJSXLogic.jsString(code))
            out.write(" }} />")
            return
        case "textarea":
            guard content.isEmpty else {
                out.write(" />")
                return
            }
        case "title":
            out.write(">")
            let text = FormatterText.trimmed(content)
            for (index, word) in text.split(whereSeparator: { $0.isMarkupSpace }).enumerated() {
                if index > 0 { out.write(" ") }
                writeEscaped(word, isCDATA: false)
            }
            writeClosing(tag)
            return
        default:
            guard !isBlank else { break }
            out.write(">{")
            out.write(text: HTMLToJSXLogic.jsString(JSXPrinter.unifyingLineBreaks(String(decoding: content, as: UTF8.self))))
            out.write("}</")
            out.write(text: tag.name)
            out.write(">")
            return
        }
        out.write(">")
        writeClosing(tag)
    }

    private mutating func writeClosing(_ tag: HTMLTag) {
        out.write("</")
        out.write(text: tag.name)
        out.write(">")
    }

    private static func templateLiteral(_ text: String) -> String {
        "`" + text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "${", with: "\\${") + "`"
    }

    private static func comment(_ raw: String) -> String {
        let text = raw
            .replacingOccurrences(of: "*/", with: "* /")
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return text.isEmpty ? "{/* */}" : "{/* \(text) */}"
    }

    // MARK: 属性

    /// 写出 `<name` 与全部属性，不含结尾的 `>`。
    private mutating func writeOpening(_ index: Int, textareaContent: ArraySlice<UInt8>? = nil) {
        let tag = tags[index]
        out.write("<")
        out.write(text: tag.name)
        for attribute in tag.attributes {
            out.write(" ")
            out.write(text: JSXPrinter.render(attribute, of: tag))
        }
        if let textareaContent {
            let text = JSXPrinter.unifyingLineBreaks(String(decoding: textareaContent, as: UTF8.self))
            out.write(" defaultValue=\"")
            out.write(text: JSXPrinter.escapedAttributeValue(text, isAttribute: false))
            out.write("\"")
        }
    }

    private static func render(_ attribute: HTMLAttribute, of tag: HTMLTag) -> String {
        let lower = attribute.name.lowercased()
        if lower == "style" {
            // 先解码再拆声明，否则实体里的 `;` 会被当成声明分隔符
            let body = HTMLToJSXLogic.styleObject(HTMLEncodeLogic.decode(attribute.value ?? ""))
            return body.isEmpty ? "style={{}}" : "style={{ \(body) }}"
        }

        let isEvent = lower.hasPrefix("on")
        let name = tag.isCustomElement && !isEvent
            ? attribute.name : formControlName(lower, of: tag) ?? HTMLToJSXLogic.mapAttributeName(attribute.name)
        guard isValidName(name) else {
            // `@click`、`v-on:click` 这类名称不能直接写成 JSX 属性。
            let value = attribute.value.map { HTMLEncodeLogic.decode($0) } ?? ""
            return "{...{ \(HTMLToJSXLogic.jsString(name)): \(HTMLToJSXLogic.jsString(value)) }}"
        }
        if !tag.isCustomElement {
            if HTMLToJSXLogic.booleanAttributes.contains(lower) { return name }
            if HTMLToJSXLogic.booleanValueAttributes.contains(lower), let value = attribute.value {
                switch value.trimmingCharacters(in: .whitespaces).lowercased() {
                case "true": return "\(name)={true}"
                case "false": return "\(name)={false}"
                default: break
                }
            }
        }
        guard let value = attribute.value else {
            // 省略值等于空字符串；JSX 里省略值表示 true，React 会忽略取 true 的普通属性。
            let isShorthand = tag.isComponent || (!tag.isCustomElement && (lower == "download" || lower == "capture"))
            return isShorthand ? name : "\(name)=\"\""
        }
        return "\(name)=\"\(escapedAttributeValue(value, isAttribute: true))\""
    }

    /// 只读初始值：React 中 `value` 与 `checked` 会锁定控件，HTML 属性的含义对应 `defaultValue`、`defaultChecked`。
    private static func formControlName(_ attribute: String, of tag: HTMLTag) -> String? {
        guard !tag.isComponent, tag.lower == "input", attribute == "value" || attribute == "checked" else { return nil }
        if attribute == "checked" { return "defaultChecked" }
        let type = tag.attributes.first { $0.name.lowercased() == "type" }?.value?.lowercased() ?? "text"
        return ["button", "checkbox", "hidden", "image", "radio", "reset", "submit"].contains(type) ? nil : "defaultValue"
    }

    private static func isValidName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first.properties.isIDStart || first == "_" || first == "$" else {
            return false
        }
        return name.unicodeScalars.allSatisfy { $0.properties.isIDContinue || $0 == "$" || $0 == "-" }
    }

    private static func escapedAttributeValue(_ value: String, isAttribute: Bool) -> String {
        let source = Array(unifyingLineBreaks(value).utf8)[...]
        var result: [UInt8] = []
        result.reserveCapacity(source.count)
        for byte in terminatingEntities(source, inAttribute: isAttribute) {
            switch byte {
            case UInt8(ascii: "\""): result.append(contentsOf: "&quot;".utf8)
            case 0x0A: result.append(contentsOf: "&#10;".utf8)
            default: result.append(byte)
            }
        }
        return String(decoding: result, as: UTF8.self)
    }
}

// MARK: - 转换逻辑

enum HTMLToJSXLogic {

    /// 把 HTML 字符串转换为 JSX 字符串。
    static func convert(_ html: String, options: HTMLToJSXOptions = HTMLToJSXOptions()) throws -> String {
        guard !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HTMLToJSXError.emptyInput
        }
        var parser = HTMLParser(html)
        try parser.parse()
        var printer = JSXPrinter(parser, indent: options.indent)
        return printer.run()
    }

    // MARK: 属性映射表

    /// 小写的 HTML / SVG 属性名 → React 属性名，取自 react-dom 19 的 `possibleStandardNames` 与事件列表。
    private static let attributeMap: [String: String] = {
        var map = [
            "class": "className", "for": "htmlFor", "accept-charset": "acceptCharset", "http-equiv": "httpEquiv",
            "panose-1": "panose1", "ondblclick": "onDoubleClick", "onfocusin": "onFocus", "onfocusout": "onBlur"
        ]
        for name in camelCaseNames.split(separator: " ") { map[name.lowercased()] = String(name) }
        for name in hyphenatedNames.split(separator: " ") { map[String(name)] = camelized(String(name)) }
        for name in eventNames.split(separator: " ") { map["on" + name.lowercased()] = "on" + name }
        return map
    }()

    private static let camelCaseNames = """
        accessKey allowFullScreen autoCapitalize autoComplete autoCorrect autoFocus autoPlay autoSave cellPadding \
        cellSpacing charSet classID colSpan contentEditable contextMenu controlsList crossOrigin dateTime \
        disablePictureInPicture disableRemotePlayback encType enterKeyHint fetchPriority formMethod formAction \
        formEncType formNoValidate formTarget frameBorder hrefLang imageSizes imageSrcSet inputMode itemID itemProp \
        itemRef itemScope itemType keyParams keyType marginWidth marginHeight maxLength mediaGroup minLength noModule \
        noValidate playsInline radioGroup readOnly referrerPolicy rowSpan spellCheck srcDoc srcLang srcSet tabIndex \
        useMap allowReorder attributeName attributeType autoReverse baseFrequency baseProfile calcMode clipPathUnits \
        contentScriptType contentStyleType diffuseConstant edgeMode externalResourcesRequired filterRes filterUnits \
        glyphRef gradientTransform gradientUnits kernelMatrix kernelUnitLength keyPoints keySplines keyTimes \
        lengthAdjust limitingConeAngle markerHeight markerUnits markerWidth maskContentUnits maskType maskUnits \
        numOctaves pathLength patternContentUnits patternTransform patternUnits pointsAtX pointsAtY pointsAtZ \
        popoverTarget popoverTargetAction preserveAlpha preserveAspectRatio primitiveUnits refX refY repeatCount \
        repeatDur requiredExtensions requiredFeatures specularConstant specularExponent spreadMethod startOffset \
        stdDeviation stitchTiles surfaceScale systemLanguage tableValues targetX targetY textLength viewBox viewTarget \
        xChannelSelector yChannelSelector zoomAndPan
        """

    private static let hyphenatedNames = """
        accent-height alignment-baseline arabic-form baseline-shift cap-height clip-path clip-rule \
        color-interpolation color-interpolation-filters color-profile color-rendering dominant-baseline \
        enable-background fill-opacity fill-rule flood-opacity flood-color font-family font-size font-size-adjust \
        font-stretch font-style font-variant font-weight glyph-name glyph-orientation-horizontal \
        glyph-orientation-vertical horiz-adv-x horiz-origin-x image-rendering letter-spacing lighting-color \
        marker-end marker-mid marker-start overline-position overline-thickness paint-order pointer-events \
        rendering-intent shape-rendering stop-color stop-opacity strikethrough-position strikethrough-thickness \
        stroke-dasharray stroke-dashoffset stroke-linecap stroke-linejoin stroke-miterlimit stroke-width \
        stroke-opacity text-anchor text-decoration text-rendering transform-origin underline-position \
        underline-thickness unicode-bidi unicode-range units-per-em v-alphabetic vector-effect vert-adv-y \
        vert-origin-x vert-origin-y v-hanging v-ideographic v-mathematical word-spacing writing-mode x-height \
        xlink:actuate xlink:arcrole xlink:href xlink:role xlink:show xlink:title xlink:type xml:base xml:lang \
        xml:space xmlns:xlink
        """

    private static let eventNames = """
        Abort AnimationEnd AnimationIteration AnimationStart AuxClick BeforeInput BeforeToggle Blur Cancel CanPlay \
        CanPlayThrough Change Click Close CompositionEnd CompositionStart CompositionUpdate ContextMenu Copy Cut Drag \
        DragEnd DragEnter DragExit DragLeave DragOver DragStart Drop DurationChange Emptied Encrypted Ended Error \
        Focus GotPointerCapture Input Invalid KeyDown KeyPress KeyUp Load LoadedData LoadedMetadata LoadStart \
        LostPointerCapture MouseDown MouseEnter MouseLeave MouseMove MouseOut MouseOver MouseUp Paste Pause Play \
        Playing PointerCancel PointerDown PointerEnter PointerLeave PointerMove PointerOut PointerOver PointerUp \
        Progress RateChange Reset Resize Scroll ScrollEnd Seeked Seeking Select Stalled Submit Suspend TimeUpdate \
        Toggle TouchCancel TouchEnd TouchMove TouchStart TransitionCancel TransitionEnd TransitionRun TransitionStart \
        VolumeChange Waiting Wheel
        """

    /// React 按布尔处理的属性：存在即为 true，JSX 中输出简写形式。
    fileprivate static let booleanAttributes: Set<String> = [
        "allowfullscreen", "async", "autofocus", "autoplay", "checked", "controls", "default", "defer", "disabled",
        "disablepictureinpicture", "disableremoteplayback", "formnovalidate", "hidden", "inert", "itemscope", "loop",
        "multiple", "muted", "nomodule", "novalidate", "open", "playsinline", "readonly", "required", "reversed",
        "scoped", "selected"
    ]

    /// 值可为 "true"/"false" 的属性：在 JSX 中转换为布尔表达式。
    fileprivate static let booleanValueAttributes: Set<String> = ["contenteditable", "draggable", "spellcheck"]

    // MARK: 命名转换

    /// 把 HTML 属性名映射为 JSX 属性名。React 不认识的名称会原样写进 DOM，不能改动。
    static func mapAttributeName(_ name: String) -> String {
        attributeMap[name.lowercased()] ?? name
    }

    private static func camelized(_ name: String) -> String {
        let parts = name.split(whereSeparator: { $0 == "-" || $0 == ":" })
        guard let first = parts.first else { return name }
        return parts.dropFirst().reduce(into: String(first)) { $0 += $1.prefix(1).uppercased() + $1.dropFirst() }
    }

    // MARK: style → JSX 对象

    /// 把 CSS 内联样式文本转换为 JSX 对象字面量内部的声明列表。
    static func styleObject(_ css: String) -> String {
        let source = FormatterText.bytes(css)
        var pairs: [String] = []
        var current: [UInt8] = []
        var colon: Int?
        var depth = 0
        var quote: UInt8?

        func finishDeclaration() {
            defer {
                current.removeAll(keepingCapacity: true)
                colon = nil
            }
            guard let colon else { return }
            let property = String(decoding: FormatterText.trimmed(current[..<colon]), as: UTF8.self)
            let value = String(decoding: FormatterText.trimmed(current[(colon + 1)...]), as: UTF8.self)
            if property.isEmpty || value.isEmpty { return }
            pairs.append("\(reactStyleKey(property)): \(jsString(value))")
        }

        var index = 0
        while index < source.count {
            let byte = source[index]
            if byte == UInt8(ascii: "\\"), index + 1 < source.count {
                current.append(byte)
                current.append(source[index + 1])
                index += 2
                continue
            }
            if let open = quote {
                if byte == open { quote = nil }
            } else if byte == UInt8(ascii: "/"), index + 1 < source.count, source[index + 1] == UInt8(ascii: "*"), depth == 0 {
                index = FormatterText.find("*/", in: source, from: index + 2).map { $0 + 2 } ?? source.count
                current.append(0x20)
                continue
            } else {
                switch byte {
                case UInt8(ascii: "\""), UInt8(ascii: "'"): quote = byte
                case UInt8(ascii: "("): depth += 1
                case UInt8(ascii: ")"): depth = max(0, depth - 1)
                case UInt8(ascii: ":") where colon == nil: colon = current.count
                case UInt8(ascii: ";") where depth == 0:
                    finishDeclaration()
                    index += 1
                    continue
                default: break
                }
            }
            current.append(byte)
            index += 1
        }
        finishDeclaration()
        return pairs.joined(separator: ", ")
    }

    private static func reactStyleKey(_ property: String) -> String {
        if property.hasPrefix("--") { return jsString(property) }
        let lower = property.lowercased()
        var key = camelized(lower)
        if lower.hasPrefix("-"), !lower.hasPrefix("-ms-") {
            key = key.prefix(1).uppercased() + key.dropFirst()
        }
        let isIdentifier = key.utf8.allSatisfy { $0.isASCIILetter || $0.isASCIIDigit } && key.utf8.first?.isASCIIDigit == false
        return isIdentifier ? key : jsString(key)
    }

    static func jsString(_ value: String) -> String {
        var out: [UInt8] = [UInt8(ascii: "\"")]
        out.reserveCapacity(value.utf8.count + 2)
        for byte in value.utf8 {
            switch byte {
            case UInt8(ascii: "\\"): out.append(contentsOf: "\\\\".utf8)
            case UInt8(ascii: "\""): out.append(contentsOf: "\\\"".utf8)
            case 0x0A: out.append(contentsOf: "\\n".utf8)
            case 0x0D: out.append(contentsOf: "\\r".utf8)
            case 0x09: out.append(contentsOf: "\\t".utf8)
            default: out.append(byte)
            }
        }
        out.append(UInt8(ascii: "\""))
        return String(decoding: out, as: UTF8.self)
    }
}
