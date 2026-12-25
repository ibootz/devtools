import Foundation

/// Markdown 预览的纯逻辑：自写的 Markdown → HTML 转换器（无第三方依赖）。
///
/// 支持：ATX 标题（1~6 级）、粗体、斜体、粗斜体、行内代码、围栏代码块（``` 与 ~~~）、
/// 引用（可嵌套）、无序/有序列表（含嵌套）、水平线、链接、图片、自动链接（`<url>`、`<email>` 与裸 URL）、
/// 反斜杠转义；正文中的 HTML 特殊字符会被转义为实体。
enum MarkdownPreviewLogic {

    // MARK: - Public API

    /// 把 Markdown 文本转换为 HTML 片段。
    static func toHTML(_ markdown: String) -> String {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        return renderBlocks(lines)
    }

    /// 把 Markdown 文本转换为带基础样式的完整 HTML 文档。
    static func toHTMLDocument(_ markdown: String, title: String = "Markdown Preview") -> String {
        let body = toHTML(markdown)
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escapeHTMLText(title))</title>
        <style>
        \(baseCSS)
        </style>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    /// 完整 HTML 文档使用的基础样式。
    static let baseCSS = """
    :root { color-scheme: light dark; }
    body { font-family: -apple-system, BlinkMacSystemFont, "Helvetica Neue", "PingFang SC", sans-serif; line-height: 1.6; margin: 24px; color: #1d1d1f; background: #ffffff; }
    h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.2em 0 0.5em; }
    h1 { font-size: 2em; border-bottom: 1px solid #e5e5e5; padding-bottom: 0.3em; }
    h2 { font-size: 1.5em; border-bottom: 1px solid #e5e5e5; padding-bottom: 0.2em; }
    p { margin: 0.6em 0; }
    a { color: #0a66c2; text-decoration: none; }
    a:hover { text-decoration: underline; }
    code { font-family: "SF Mono", Menlo, Monaco, monospace; background: #f5f5f7; padding: 0.15em 0.35em; border-radius: 4px; font-size: 0.9em; }
    pre { background: #f5f5f7; padding: 12px; border-radius: 6px; overflow-x: auto; }
    pre code { background: transparent; padding: 0; font-size: 0.9em; }
    blockquote { border-left: 4px solid #d0d0d5; margin: 0.8em 0; padding: 0.1em 1em; color: #555555; }
    ul, ol { padding-left: 1.8em; margin: 0.5em 0; }
    li { margin: 0.2em 0; }
    hr { border: none; border-top: 1px solid #e5e5e5; margin: 1.5em 0; }
    img { max-width: 100%; }
    @media (prefers-color-scheme: dark) {
      body { color: #e6e6e8; background: #262626; }
      a { color: #6cb0ff; }
      code, pre, th { background: #333336; }
      h1, h2, hr, table, th, td, blockquote { border-color: #48484c; }
      blockquote { color: #a8a8ad; }
    }
    """

    // MARK: - Block 解析

    private struct ListMarker {
        let indent: Int
        let ordered: Bool
        let startNumber: Int
        let content: String
    }

    private struct Heading {
        let level: Int
        let text: String
    }

    private struct FenceInfo {
        let char: Character
        let count: Int
        let language: String
    }

    private static func renderBlocks(_ lines: [String]) -> String {
        var blocks: [String] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            if isBlank(line) {
                i += 1
                continue
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // 围栏代码块
            if let fence = fenceInfo(trimmed) {
                var codeLines: [String] = []
                var j = i + 1
                while j < lines.count {
                    let candidate = lines[j].trimmingCharacters(in: .whitespaces)
                    if isClosingFence(candidate, char: fence.char, count: fence.count) {
                        j += 1
                        break
                    }
                    codeLines.append(lines[j])
                    j += 1
                }
                let escaped = escapeHTMLText(codeLines.joined(separator: "\n"))
                let classAttr = fence.language.isEmpty
                    ? ""
                    : " class=\"language-\(escapeHTMLAttribute(fence.language))\""
                blocks.append("<pre><code\(classAttr)>\(escaped)</code></pre>")
                i = j
                continue
            }

            // 水平线（需先于列表判断，避免 `* * *` 被当成列表项）
            if isThematicBreak(trimmed) {
                blocks.append("<hr>")
                i += 1
                continue
            }

            // 标题
            if let heading = parseHeading(trimmed) {
                blocks.append("<h\(heading.level)>\(renderInline(heading.text))</h\(heading.level)>")
                i += 1
                continue
            }

            // 引用
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                var j = i
                while j < lines.count {
                    let candidate = lines[j].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    var content = String(candidate.dropFirst())
                    if content.hasPrefix(" ") || content.hasPrefix("\t") {
                        content.removeFirst()
                    }
                    quoteLines.append(content)
                    j += 1
                }
                blocks.append("<blockquote>\(renderBlocks(quoteLines))</blockquote>")
                i = j
                continue
            }

            // 列表
            if listMarker(line) != nil {
                let (html, next) = renderList(lines, start: i)
                if next > i {
                    blocks.append(html)
                    i = next
                    continue
                }
            }

            // 段落：收集连续的非空、非块起始行
            var paragraphLines: [String] = [trimmed]
            var j = i + 1
            while j < lines.count {
                let candidate = lines[j]
                if isBlank(candidate) { break }
                if isBlockStart(candidate) { break }
                paragraphLines.append(candidate.trimmingCharacters(in: .whitespaces))
                j += 1
            }
            blocks.append("<p>\(renderInline(paragraphLines.joined(separator: "\n")))</p>")
            i = j
        }

        return blocks.joined(separator: "\n")
    }

    private static func renderList(_ lines: [String], start: Int) -> (html: String, next: Int) {
        guard let firstMarker = listMarker(lines[start]) else { return ("", start) }
        let baseIndent = firstMarker.indent
        let ordered = firstMarker.ordered
        let startNumber = firstMarker.startNumber

        var items: [[String]] = []
        var i = start

        while i < lines.count {
            let line = lines[i]

            if isBlank(line) {
                var j = i + 1
                while j < lines.count && isBlank(lines[j]) { j += 1 }
                guard j < lines.count else { break }
                let nextLine = lines[j]
                if let marker = listMarker(nextLine) {
                    let continues = marker.indent > baseIndent
                        || (marker.indent == baseIndent && marker.ordered == ordered)
                    guard continues else { break }
                    i = j
                    continue
                }
                guard leadingSpaces(nextLine) > baseIndent else { break }
                i = j
                continue
            }

            if let marker = listMarker(line) {
                if marker.indent < baseIndent { break }
                if marker.indent == baseIndent {
                    guard marker.ordered == ordered else { break }
                    items.append([marker.content])
                    i += 1
                    continue
                }
                // 缩进更深的列表项属于当前项的嵌套内容
                guard !items.isEmpty else { break }
                items[items.count - 1].append(line)
                i += 1
                continue
            }

            if leadingSpaces(line) > baseIndent, !items.isEmpty {
                items[items.count - 1].append(line)
                i += 1
                continue
            }
            break
        }

        var renderedItems: [String] = []
        for item in items {
            let firstContent = item.first ?? ""
            let continuation = Array(item.dropFirst())
            let nestedHTML = continuation.isEmpty ? "" : renderBlocks(dedent(continuation))
            let head = firstContent.isEmpty ? "" : renderInline(firstContent)
            renderedItems.append("<li>\(head)\(nestedHTML)</li>")
        }

        let tag = ordered ? "ol" : "ul"
        let opener: String
        if ordered && startNumber != 1 {
            opener = "<ol start=\"\(startNumber)\">"
        } else {
            opener = "<\(tag)>"
        }
        return (opener + renderedItems.joined() + "</\(tag)>", i)
    }

    private static func dedent(_ lines: [String]) -> [String] {
        let indents = lines.filter { !isBlank($0) }.map { leadingSpaces($0) }
        let minIndent = indents.min() ?? 0
        return lines.map { line in
            if isBlank(line) { return "" }
            let removeCount = min(minIndent, leadingSpaces(line))
            return String(line.dropFirst(removeCount))
        }
    }

    private static func isBlank(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func leadingSpaces(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " || ch == "\t" { count += 1 } else { break }
        }
        return count
    }

    private static func fenceInfo(_ trimmed: String) -> FenceInfo? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        var count = 0
        for ch in trimmed {
            if ch == first { count += 1 } else { break }
        }
        guard count >= 3 else { return nil }
        let info = String(trimmed.dropFirst(count)).trimmingCharacters(in: .whitespaces)
        if first == "`" && info.contains("`") { return nil }
        let language = info.split(separator: " ").first.map(String.init) ?? ""
        return FenceInfo(char: first, count: count, language: language)
    }

    private static func isClosingFence(_ trimmed: String, char: Character, count: Int) -> Bool {
        guard trimmed.count >= count else { return false }
        return trimmed.allSatisfy { $0 == char }
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let compact = trimmed.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first,
              first == "-" || first == "*" || first == "_" else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func parseHeading(_ trimmed: String) -> Heading? {
        guard trimmed.hasPrefix("#") else { return nil }
        var count = 0
        for ch in trimmed {
            if ch == "#" { count += 1 } else { break }
        }
        guard (1...6).contains(count) else { return nil }
        let rest = trimmed.dropFirst(count)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        if let trailing = text.range(of: #"\s+#+\s*$"#, options: .regularExpression) {
            text.removeSubrange(trailing)
            text = text.trimmingCharacters(in: .whitespaces)
        }
        return Heading(level: count, text: text)
    }

    private static func listMarker(_ line: String) -> ListMarker? {
        let indent = leadingSpaces(line)
        let rest = String(line.dropFirst(indent))
        guard let first = rest.first else { return nil }

        if first == "-" || first == "*" || first == "+" {
            let after = rest.dropFirst()
            if let sp = after.first, sp == " " || sp == "\t" {
                let content = String(after.dropFirst()).trimmingCharacters(in: .whitespaces)
                return ListMarker(indent: indent, ordered: false, startNumber: 0, content: content)
            }
        }

        var digits = ""
        var index = rest.startIndex
        while index < rest.endIndex, rest[index].isASCII, rest[index].isNumber, digits.count < 9 {
            digits.append(rest[index])
            index = rest.index(after: index)
        }
        if !digits.isEmpty, index < rest.endIndex, rest[index] == "." || rest[index] == ")" {
            let afterDelimiter = rest.index(after: index)
            if afterDelimiter < rest.endIndex, rest[afterDelimiter] == " " || rest[afterDelimiter] == "\t" {
                let content = String(rest[rest.index(after: afterDelimiter)...]).trimmingCharacters(in: .whitespaces)
                return ListMarker(
                    indent: indent,
                    ordered: true,
                    startNumber: Int(digits) ?? 1,
                    content: content
                )
            }
        }
        return nil
    }

    private static func isBlockStart(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return true }
        if trimmed.hasPrefix("\\") { return false }
        if fenceInfo(trimmed) != nil { return true }
        if isThematicBreak(trimmed) { return true }
        if parseHeading(trimmed) != nil { return true }
        if trimmed.hasPrefix(">") { return true }
        if listMarker(line) != nil { return true }
        return false
    }

    // MARK: - Inline 解析

    private struct ParsedLink {
        let label: String
        let url: String
        let title: String?
        let end: Int
    }

    private struct ParsedEmphasis {
        let html: String
        let end: Int
    }

    private static let escapableCharacters: Set<Character> = Set("\\`*_{}[]()#+-.!>~|")

    private static func renderInline(_ text: String) -> String {
        let chars = Array(text)
        let n = chars.count
        var result = ""
        result.reserveCapacity(n * 2)
        var i = 0

        while i < n {
            let ch = chars[i]

            // 反斜杠转义
            if ch == "\\", i + 1 < n, escapableCharacters.contains(chars[i + 1]) {
                result += escapeHTMLText(String(chars[i + 1]))
                i += 2
                continue
            }

            // 行内代码
            if ch == "`", let parsed = parseCodeSpan(chars, start: i) {
                result += parsed.html
                i = parsed.end
                continue
            }

            // 图片
            if ch == "!", i + 1 < n, chars[i + 1] == "[" {
                if let parsed = parseLinkLike(chars, openBracket: i + 1) {
                    var attrs = "src=\"\(escapeHTMLAttribute(parsed.url))\" alt=\"\(escapeHTMLAttribute(parsed.label))\""
                    if let title = parsed.title, !title.isEmpty {
                        attrs += " title=\"\(escapeHTMLAttribute(title))\""
                    }
                    result += "<img \(attrs)>"
                    i = parsed.end
                    continue
                }
            }

            // 链接
            if ch == "[", let parsed = parseLinkLike(chars, openBracket: i) {
                var attrs = "href=\"\(escapeHTMLAttribute(parsed.url))\""
                if let title = parsed.title, !title.isEmpty {
                    attrs += " title=\"\(escapeHTMLAttribute(title))\""
                }
                result += "<a \(attrs)>\(renderInline(parsed.label))</a>"
                i = parsed.end
                continue
            }

            // 尖括号自动链接
            if ch == "<", let parsed = parseAutolink(chars, start: i) {
                result += "<a href=\"\(escapeHTMLAttribute(parsed.href))\">\(escapeHTMLText(parsed.display))</a>"
                i = parsed.end
                continue
            }

            // 裸 URL 自动链接
            if ch == "h" || ch == "H", let parsed = parseBareURL(chars, start: i) {
                result += "<a href=\"\(escapeHTMLAttribute(parsed.url))\">\(escapeHTMLText(parsed.url))</a>"
                i = parsed.end
                continue
            }

            // 强调（粗体 / 斜体 / 粗斜体）
            if ch == "*" || ch == "_", let parsed = parseEmphasis(chars, start: i) {
                result += parsed.html
                i = parsed.end
                continue
            }

            result += escapeHTMLText(String(ch))
            i += 1
        }

        return result
    }

    private static func parseCodeSpan(_ chars: [Character], start: Int) -> (html: String, end: Int)? {
        let n = chars.count
        var tickCount = 0
        var j = start
        while j < n && chars[j] == "`" {
            tickCount += 1
            j += 1
        }
        var k = j
        while k < n {
            if chars[k] == "`" {
                var run = 0
                var end = k
                while end < n && chars[end] == "`" {
                    run += 1
                    end += 1
                }
                if run == tickCount {
                    var content = String(chars[j..<k])
                    if content.count >= 2, content.first == " ", content.last == " ",
                       content.contains(where: { $0 != " " }) {
                        content = String(content.dropFirst().dropLast())
                    }
                    return ("<code>" + escapeHTMLText(content) + "</code>", end)
                }
                k = end
            } else {
                k += 1
            }
        }
        return nil
    }

    private static func parseLinkLike(_ chars: [Character], openBracket: Int) -> ParsedLink? {
        let n = chars.count
        var depth = 0
        var j = openBracket
        var closeBracket: Int?

        while j < n {
            let c = chars[j]
            if c == "\\", j + 1 < n {
                j += 2
                continue
            }
            if c == "[" {
                depth += 1
            } else if c == "]" {
                depth -= 1
                if depth == 0 {
                    closeBracket = j
                    break
                }
            }
            j += 1
        }
        guard let close = closeBracket, close + 1 < n, chars[close + 1] == "(" else { return nil }

        var p = close + 2
        var parenDepth = 1
        var closeParen: Int?
        while p < n {
            let c = chars[p]
            if c == "\\", p + 1 < n {
                p += 2
                continue
            }
            if c == "(" {
                parenDepth += 1
            } else if c == ")" {
                parenDepth -= 1
                if parenDepth == 0 {
                    closeParen = p
                    break
                }
            }
            p += 1
        }
        guard let closeP = closeParen else { return nil }

        let label = String(chars[(openBracket + 1)..<close])
        let inside = String(chars[(close + 2)..<closeP]).trimmingCharacters(in: .whitespaces)
        let (url, title) = parseDestination(inside)
        return ParsedLink(label: label, url: url, title: title, end: closeP + 1)
    }

    private static func parseDestination(_ inside: String) -> (url: String, title: String?) {
        guard !inside.isEmpty else { return ("", nil) }
        if inside.hasPrefix("<"), let close = inside.firstIndex(of: ">") {
            let url = String(inside[inside.index(after: inside.startIndex)..<close])
            let rest = String(inside[inside.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            return (url, parseTitle(rest))
        }
        let parts = inside.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
        let url = parts.first ?? ""
        if parts.count > 1 {
            return (url, parseTitle(parts[1...].joined(separator: " ")))
        }
        return (url, nil)
    }

    private static func parseTitle(_ raw: String) -> String? {
        guard raw.count >= 2, let first = raw.first, let last = raw.last else { return nil }
        if (first == "\"" && last == "\"") || (first == "'" && last == "'") {
            return String(raw.dropFirst().dropLast())
        }
        if first == "(" && last == ")" {
            return String(raw.dropFirst().dropLast())
        }
        return nil
    }

    private static func parseAutolink(_ chars: [Character], start: Int) -> (href: String, display: String, end: Int)? {
        let n = chars.count
        var j = start + 1
        while j < n {
            let c = chars[j]
            if c == ">" { break }
            if c.isWhitespace || c == "<" { return nil }
            if j - start > 2048 { return nil }
            j += 1
        }
        guard j < n, chars[j] == ">" else { return nil }
        let inner = String(chars[(start + 1)..<j])
        guard !inner.isEmpty else { return nil }
        let lower = inner.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("ftp://") {
            return (inner, inner, j + 1)
        }
        if lower.hasPrefix("mailto:") {
            return (inner, String(inner.dropFirst("mailto:".count)), j + 1)
        }
        if isEmailLike(inner) {
            return ("mailto:" + inner, inner, j + 1)
        }
        return nil
    }

    private static func isEmailLike(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return false }
        let domain = parts[1]
        guard domain.contains("."), !domain.hasPrefix("."), !domain.hasSuffix(".") else { return false }
        return true
    }

    private static func parseBareURL(_ chars: [Character], start: Int) -> (url: String, end: Int)? {
        let n = chars.count
        if start > 0 {
            let prev = chars[start - 1]
            if isAlphanumeric(prev) || prev == "_" || prev == "/" || prev == ":" || prev == "@" || prev == "." || prev == "-" {
                return nil
            }
        }
        let probe = String(chars[start..<min(n, start + 8)]).lowercased()
        let prefixLength: Int
        if probe.hasPrefix("https://") {
            prefixLength = 8
        } else if probe.hasPrefix("http://") {
            prefixLength = 7
        } else {
            return nil
        }

        var j = start
        while j < n {
            let c = chars[j]
            if c.isWhitespace || c == "<" || c == ">" || c == "\"" || c == "`" { break }
            j += 1
        }
        var urlChars = Array(chars[start..<j])
        while let last = urlChars.last, ".,;:!?'*_~".contains(last) {
            urlChars.removeLast()
        }
        while let last = urlChars.last, last == ")" {
            let opens = urlChars.filter { $0 == "(" }.count
            let closes = urlChars.filter { $0 == ")" }.count
            if closes > opens {
                urlChars.removeLast()
            } else {
                break
            }
        }
        let url = String(urlChars)
        guard url.count > prefixLength else { return nil }
        return (url, start + urlChars.count)
    }

    private static func parseEmphasis(_ chars: [Character], start: Int) -> ParsedEmphasis? {
        let n = chars.count
        let ch = chars[start]
        var runLength = 0
        var cursor = start
        while cursor < n, chars[cursor] == ch, runLength < 3 {
            runLength += 1
            cursor += 1
        }
        guard runLength >= 1, cursor < n, !chars[cursor].isWhitespace else { return nil }
        if ch == "_", start > 0, isAlphanumeric(chars[start - 1]) { return nil }

        let contentStart = cursor
        var k = contentStart
        while k < n {
            if chars[k] == "\\", k + 1 < n {
                k += 2
                continue
            }
            if chars[k] == ch {
                let runStart = k
                var end = k
                while end < n, chars[end] == ch { end += 1 }
                let closingRun = end - runStart
                let beforeIsWhitespace = runStart == 0 || chars[runStart - 1].isWhitespace
                let afterIsAlphanumeric = end < n && isAlphanumeric(chars[end])
                let validClosing = !beforeIsWhitespace && !(ch == "_" && afterIsAlphanumeric)
                if validClosing {
                    var contentEnd: Int?
                    var nextIndex: Int?
                    if closingRun == runLength {
                        contentEnd = runStart
                        nextIndex = end
                    } else if runLength == 2 && closingRun == 3 {
                        // **bold *italic***
                        contentEnd = runStart + 1
                        nextIndex = end
                    } else if runLength == 1 && closingRun == 3 {
                        // *italic **bold***
                        contentEnd = runStart + 2
                        nextIndex = end
                    }
                    if let contentEnd, let nextIndex {
                        let content = String(chars[contentStart..<contentEnd])
                        let inner = renderInline(content)
                        let html: String
                        switch runLength {
                        case 3: html = "<strong><em>\(inner)</em></strong>"
                        case 2: html = "<strong>\(inner)</strong>"
                        default: html = "<em>\(inner)</em>"
                        }
                        return ParsedEmphasis(html: html, end: nextIndex)
                    }
                }
                k = end
            } else {
                k += 1
            }
        }
        return nil
    }

    private static func isAlphanumeric(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber
    }

    // MARK: - HTML 转义

    private static func escapeHTMLText(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            default: out.append(ch)
            }
        }
        return out
    }

    private static func escapeHTMLAttribute(_ text: String) -> String {
        escapeHTMLText(text).replacingOccurrences(of: "\"", with: "&quot;")
    }
}
