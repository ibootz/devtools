import Foundation

/// 标记类语言的词法模式：HTML、ERB 模板、XML。
enum MarkupMode {
    case html
    case erb
    case xml
}

/// 标记语言 token。所有 `raw` 都保留原始文本（不做大小写或属性改写）。
enum MarkupToken: Equatable {
    case doctype(String)
    case processingInstruction(String)
    case comment(String)
    case cdata(String)
    case openTag(name: String, raw: String, selfClosing: Bool)
    case closeTag(name: String, raw: String)
    /// `<script>`、`<style>`、`<pre>`、`<textarea>` 等原始文本元素：内容原样保留。
    case rawElement(name: String, openRaw: String, content: String, closeRaw: String)
    case erbTag(String)
    case text(String)
}

/// HTML / ERB / XML 共用的词法分析器。
struct MarkupTokenizer {
    let chars: [Character]
    let mode: MarkupMode
    var i: Int = 0

    private static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input",
        "link", "meta", "param", "source", "track", "wbr"
    ]

    private static let rawElements: Set<String> = ["script", "style", "pre", "textarea"]

    init(_ input: String, mode: MarkupMode) {
        self.chars = Array(input)
        self.mode = mode
    }

    static func tokenize(_ input: String, mode: MarkupMode) throws -> [MarkupToken] {
        var tokenizer = MarkupTokenizer(input, mode: mode)
        return try tokenizer.run()
    }

    private var n: Int { chars.count }

    private func isWhitespace(_ c: Character) -> Bool {
        c.isWhitespace
    }

    /// ASCII 忽略大小写比较（tag 名等均为 ASCII）。
    private func matchesLower(_ target: String, at index: Int) -> Bool {
        let t = Array(target.lowercased())
        guard index >= 0, index + t.count <= chars.count else { return false }
        for k in 0..<t.count {
            if String(chars[index + k]).lowercased() != String(t[k]) {
                return false
            }
        }
        return true
    }

    private func find(_ target: String, from start: Int) -> Int? {
        guard start < n else { return nil }
        for idx in start...(n - 1) where matchesLower(target, at: idx) {
            return idx
        }
        return nil
    }

    private func isERBStart(at index: Int) -> Bool {
        mode == .erb && index + 1 < n && chars[index] == "<" && chars[index + 1] == "%"
    }

    private func isMarkupStart(at index: Int) -> Bool {
        guard index < n, chars[index] == "<", index + 1 < n else { return false }
        if isERBStart(at: index) { return true }
        let next = chars[index + 1]
        return next == "!" || next == "?" || next == "/" || next.isLetter
    }

    private mutating func scanERBTag() throws -> MarkupToken {
        let start = i
        i += 2
        guard let end = find("%>", from: i) else {
            throw FormatterError.malformed("ERB 标签未闭合（缺少 %>）")
        }
        i = end + 2
        return .erbTag(String(chars[start..<i]))
    }

    private mutating func scanComment() throws -> MarkupToken {
        let start = i
        i += 4
        guard let end = find("-->", from: i) else {
            throw FormatterError.malformed("HTML/XML 注释未闭合（缺少 -->）")
        }
        i = end + 3
        return .comment(String(chars[start..<i]))
    }

    private mutating func scanCDATA() throws -> MarkupToken {
        let start = i
        i += 9
        guard let end = find("]]>", from: i) else {
            throw FormatterError.malformed("CDATA 未闭合（缺少 ]]>）")
        }
        i = end + 3
        return .cdata(String(chars[start..<i]))
    }

    private mutating func scanProcessingInstruction() throws -> MarkupToken {
        let start = i
        i += 2
        guard let end = find("?>", from: i) else {
            throw FormatterError.malformed("处理指令未闭合（缺少 ?>）")
        }
        i = end + 2
        return .processingInstruction(String(chars[start..<i]))
    }

    /// `<!DOCTYPE ...>` 或 `<!ENTITY ...>`，内部子集 `[...]` 里的 `>` 不视为结束。
    private mutating func scanDeclaration() throws -> MarkupToken {
        let start = i
        i += 2
        var bracketDepth = 0
        var quote: Character?
        while i < n {
            if isERBStart(at: i) {
                guard let end = find("%>", from: i + 2) else {
                    throw FormatterError.malformed("ERB 标签未闭合（缺少 %>）")
                }
                i = end + 2
                continue
            }
            let c = chars[i]
            if let q = quote {
                if c == q { quote = nil }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == "[" {
                bracketDepth += 1
            } else if c == "]" {
                bracketDepth = max(0, bracketDepth - 1)
            } else if c == ">" && bracketDepth == 0 {
                i += 1
                return .doctype(String(chars[start..<i]))
            }
            i += 1
        }
        throw FormatterError.malformed("声明未闭合（缺少 >）")
    }

    private mutating func scanCloseTag() throws -> MarkupToken {
        let start = i
        i += 2
        var nameStart = i
        while nameStart < n && isWhitespace(chars[nameStart]) { nameStart += 1 }
        var nameEnd = nameStart
        while nameEnd < n && !isWhitespace(chars[nameEnd]) && chars[nameEnd] != ">" && chars[nameEnd] != "/" {
            nameEnd += 1
        }
        guard nameEnd > nameStart else {
            throw FormatterError.malformed("结束标签缺少名称")
        }
        let rawName = String(chars[nameStart..<nameEnd])
        let name = mode == .xml ? rawName : rawName.lowercased()
        guard let end = find(">", from: nameEnd) else {
            throw FormatterError.malformed("结束标签未闭合（缺少 >）")
        }
        i = end + 1
        return .closeTag(name: name, raw: String(chars[start..<i]))
    }

    private mutating func scanOpenTag() throws -> MarkupToken {
        let start = i
        i += 1
        var quote: Character?
        while i < n {
            if isERBStart(at: i) {
                guard let end = find("%>", from: i + 2) else {
                    throw FormatterError.malformed("ERB 标签未闭合（缺少 %>）")
                }
                i = end + 2
                continue
            }
            let c = chars[i]
            if let q = quote {
                if c == q { quote = nil }
                i += 1
                continue
            }
            if c == "\"" || c == "'" {
                quote = c
                i += 1
                continue
            }
            if c == ">" {
                i += 1
                break
            }
            if c == "<" {
                throw FormatterError.malformed("标签未闭合（缺少 >）")
            }
            i += 1
        }
        guard i <= n, i > start, chars[i - 1] == ">" else {
            throw FormatterError.malformed("标签未闭合（缺少 >）")
        }
        let tagEnd = i // 指向 `>` 之后
        let raw = String(chars[start..<tagEnd])

        // 解析标签名
        var k = start + 1
        while k < tagEnd - 1 && isWhitespace(chars[k]) { k += 1 }
        let nameStart = k
        while k < tagEnd - 1 && !isWhitespace(chars[k]) && chars[k] != ">" && chars[k] != "/" {
            k += 1
        }
        guard k > nameStart else {
            throw FormatterError.malformed("标签名缺失")
        }
        let rawName = String(chars[nameStart..<k])
        let name = mode == .xml ? rawName : rawName.lowercased()

        // 是否自闭合：`>` 前（忽略空白）是否是 `/`
        var back = tagEnd - 2
        while back > start && isWhitespace(chars[back]) { back -= 1 }
        var selfClosing = chars[back] == "/"
        if mode == .html && MarkupTokenizer.voidElements.contains(name) {
            selfClosing = true
        }

        // 原始文本元素：内容原样保留直到对应结束标签
        if mode != .xml, !selfClosing, MarkupTokenizer.rawElements.contains(name) {
            let contentStart = tagEnd
            var search = contentStart
            var closeStart: Int?
            while search < n {
                guard let lt = find("<", from: search) else { break }
                if lt + 1 < n, chars[lt + 1] == "/", matchesLower(name, at: lt + 2) {
                    let after = lt + 2 + name.count
                    if after >= n || isWhitespace(chars[after]) || chars[after] == ">" {
                        closeStart = lt
                        break
                    }
                }
                search = lt + 1
            }
            guard let cs = closeStart, let gt = find(">", from: cs) else {
                throw FormatterError.malformed("<\(name)> 标签未闭合")
            }
            let content = String(chars[contentStart..<cs])
            let closeRaw = String(chars[cs...(gt)])
            i = gt + 1
            return .rawElement(name: name, openRaw: raw, content: content, closeRaw: closeRaw)
        }

        return .openTag(name: name, raw: raw, selfClosing: selfClosing)
    }

    private mutating func run() throws -> [MarkupToken] {
        var tokens: [MarkupToken] = []
        while i < n {
            if chars[i] == "<", isMarkupStart(at: i) {
                if isERBStart(at: i) {
                    tokens.append(try scanERBTag())
                } else if matchesLower("<!--", at: i) {
                    tokens.append(try scanComment())
                } else if matchesLower("<![cdata[", at: i) {
                    tokens.append(try scanCDATA())
                } else if matchesLower("<!", at: i) {
                    tokens.append(try scanDeclaration())
                } else if matchesLower("<?", at: i) {
                    tokens.append(try scanProcessingInstruction())
                } else if chars[i + 1] == "/" {
                    tokens.append(try scanCloseTag())
                } else {
                    tokens.append(try scanOpenTag())
                }
            } else {
                let start = i
                i += 1
                while i < n && !(chars[i] == "<" && isMarkupStart(at: i)) {
                    i += 1
                }
                tokens.append(.text(String(chars[start..<i])))
            }
        }
        return tokens
    }
}
