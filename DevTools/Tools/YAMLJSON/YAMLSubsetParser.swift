import Foundation

// MARK: - YAML 子集解析器实现

extension YAMLToJSONLogic {

    struct LineInfo {
        let number: Int
        let indent: Int
        let content: String
        let raw: String
    }

    struct BlockHeader {
        enum Chomp {
            case clip
            case strip
            case keep
        }

        let isFolded: Bool
        let chomp: Chomp
        let explicitIndent: Int?
    }

    struct Parser {
        let lines: [String]
        var index: Int = 0

        init(_ input: String) {
            let normalized = input
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            self.lines = normalized.components(separatedBy: "\n")
        }

        func error(_ message: String, line: Int, column: Int = 1) -> ParseError {
            ParseError(message: message, line: max(1, line), column: max(1, column))
        }

        // MARK: 行工具

        mutating func skipIgnorable() {
            while index < lines.count {
                let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed.hasPrefix("#") {
                    index += 1
                } else {
                    break
                }
            }
        }

        func lineInfo(_ raw: String, number: Int) throws -> LineInfo {
            let chars = Array(raw)
            var indent = 0
            while indent < chars.count && chars[indent] == " " {
                indent += 1
            }
            if indent < chars.count && chars[indent] == "\t" {
                let remainder = String(chars[indent...]).trimmingCharacters(in: .whitespaces)
                if remainder.isEmpty || remainder.hasPrefix("#") {
                    return LineInfo(number: number, indent: indent, content: "", raw: raw)
                }
                throw error("缩进中不能使用 Tab", line: number, column: indent + 1)
            }
            let rest = String(chars[indent...])
            let withoutComment = stripComment(rest)
            let content = withoutComment.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
            return LineInfo(number: number, indent: indent, content: content, raw: raw)
        }

        func stripComment(_ text: String) -> String {
            let chars = Array(text)
            var result = ""
            var i = 0
            var inSingle = false
            var inDouble = false
            var escaped = false
            while i < chars.count {
                let ch = chars[i]
                let prev: Character? = i > 0 ? chars[i - 1] : nil
                if inDouble {
                    result.append(ch)
                    if escaped {
                        escaped = false
                    } else if ch == "\\" {
                        escaped = true
                    } else if ch == "\"" {
                        inDouble = false
                    }
                    i += 1
                    continue
                }
                if inSingle {
                    result.append(ch)
                    if ch == "'" {
                        if i + 1 < chars.count && chars[i + 1] == "'" {
                            result.append("'")
                            i += 2
                            continue
                        }
                        inSingle = false
                    }
                    i += 1
                    continue
                }
                if ch == "#" && (prev == nil || prev == " " || prev == "\t") {
                    break
                }
                if ch == "\"" && canStartQuote(prev) {
                    inDouble = true
                } else if ch == "'" && canStartQuote(prev) {
                    inSingle = true
                }
                result.append(ch)
                i += 1
            }
            return result
        }

        func canStartQuote(_ prev: Character?) -> Bool {
            guard let prev else { return true }
            return prev == " " || prev == "\t" || prev == ":" || prev == "{" || prev == "[" || prev == "," || prev == "-"
        }

        mutating func peekInfo() throws -> LineInfo? {
            skipIgnorable()
            guard index < lines.count else { return nil }
            return try lineInfo(lines[index], number: index + 1)
        }

        func preview(_ text: String) -> String {
            if text.count <= 24 { return text }
            return String(text.prefix(24)) + "…"
        }

        // MARK: 文档

        mutating func parseDocument() throws -> JSONValue {
            skipIgnorable()
            if index < lines.count {
                let info = try lineInfo(lines[index], number: index + 1)
                if info.indent == 0 && info.content == "---" {
                    index += 1
                    skipIgnorable()
                } else if info.indent == 0 && info.content.hasPrefix("--- ") {
                    throw error("不支持 '---' 后跟内容的写法", line: info.number, column: 1)
                }
            }
            if let first = try peekInfo() {
                if first.indent == 0 && first.content == "..." {
                    index += 1
                    try ensureOnlyTrailing()
                    return .null
                }
                let value = try parseNode(indent: first.indent)
                while let rest = try peekInfo() {
                    if rest.indent == 0 && rest.content == "..." {
                        index += 1
                        try ensureOnlyTrailing()
                        break
                    }
                    if rest.indent == 0 && rest.content == "---" {
                        throw error("不支持多文档 YAML", line: rest.number, column: 1)
                    }
                    throw error("意外的内容：\(preview(rest.content))", line: rest.number, column: rest.indent + 1)
                }
                return value
            }
            return .null
        }

        mutating func ensureOnlyTrailing() throws {
            if let info = try peekInfo() {
                throw error("文档结束标记 '...' 之后存在内容", line: info.number, column: info.indent + 1)
            }
        }

        // MARK: 节点分发

        mutating func parseNode(indent: Int) throws -> JSONValue {
            skipIgnorable()
            guard index < lines.count else { return .null }
            let info = try lineInfo(lines[index], number: index + 1)
            if info.content.isEmpty {
                index += 1
                return try parseNode(indent: indent)
            }
            if info.indent < indent {
                return .null
            }
            if isSequenceMarker(info.content) {
                return try parseSequence(indent: info.indent)
            }
            if let first = info.content.first, first == "[" || first == "{" {
                index += 1
                return try parseFlowValue(info.content, line: info.number, columnHint: info.indent + 1)
            }
            if let first = info.content.first, first == "|" || first == ">" {
                index += 1
                return try parseBlockScalar(header: info.content, parentIndent: info.indent, line: info.number)
            }
            if try splitMappingEntry(info.content, line: info.number) != nil {
                return try parseMapping(indent: info.indent)
            }
            index += 1
            return try parseInlineValue(info.content, line: info.number, columnHint: info.indent + 1)
        }

        // MARK: 块映射

        mutating func parseMapping(indent: Int, firstEntry: (content: String, line: Int)? = nil) throws -> JSONValue {
            var entries: [JSONMember] = []
            var pending: (content: String, line: Int)? = firstEntry
            while true {
                let content: String
                let lineNumber: Int
                if let pendingEntry = pending {
                    pending = nil
                    content = pendingEntry.content
                    lineNumber = pendingEntry.line
                } else {
                    skipIgnorable()
                    guard index < lines.count else { break }
                    let info = try lineInfo(lines[index], number: index + 1)
                    if info.content.isEmpty {
                        index += 1
                        continue
                    }
                    if info.indent < indent { break }
                    if info.indent > indent {
                        throw error("意外的缩进", line: info.number, column: info.indent + 1)
                    }
                    if info.indent == 0 && (info.content == "..." || info.content == "---") { break }
                    if isSequenceMarker(info.content) { break }
                    index += 1
                    content = info.content
                    lineNumber = info.number
                }
                guard let split = try splitMappingEntry(content, line: lineNumber) else {
                    throw error("期望键值对（缺少 ':'）", line: lineNumber, column: indent + 1)
                }
                let value = try parseMappingValue(split.value, mapIndent: indent, line: lineNumber)
                entries.append(JSONMember(key: split.key, value: value))
            }
            return .object(entries)
        }

        mutating func parseMappingValue(_ raw: String, mapIndent: Int, line: Int) throws -> JSONValue {
            if raw.isEmpty {
                skipIgnorable()
                guard index < lines.count else { return .null }
                let next = try lineInfo(lines[index], number: index + 1)
                if next.content.isEmpty { return .null }
                if next.indent > mapIndent {
                    return try parseNode(indent: next.indent)
                }
                if next.indent == mapIndent && isSequenceMarker(next.content) {
                    return try parseSequence(indent: mapIndent)
                }
                return .null
            }
            if let first = raw.first, first == "|" || first == ">" {
                return try parseBlockScalar(header: raw, parentIndent: mapIndent, line: line)
            }
            return try parseInlineValue(raw, line: line, columnHint: mapIndent + 1)
        }

        func splitMappingEntry(_ content: String, line: Int) throws -> (key: String, value: String)? {
            let chars = Array(content)
            guard !chars.isEmpty else { return nil }
            let first = chars[0]
            if first == "[" || first == "{" {
                return nil
            }
            if first == "\"" || first == "'" {
                let parsed = try YAMLJSONSupport.parseQuoted(chars, start: 0, line: line, columnBase: 1)
                var i = parsed.end
                while i < chars.count && (chars[i] == " " || chars[i] == "\t") {
                    i += 1
                }
                guard i < chars.count, chars[i] == ":" else { return nil }
                let value = String(chars[(i + 1)...]).trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
                return (parsed.value, value)
            }
            var i = 0
            var inSingle = false
            var inDouble = false
            var escaped = false
            var depth = 0
            while i < chars.count {
                let ch = chars[i]
                let prev: Character? = i > 0 ? chars[i - 1] : nil
                if inDouble {
                    if escaped {
                        escaped = false
                    } else if ch == "\\" {
                        escaped = true
                    } else if ch == "\"" {
                        inDouble = false
                    }
                    i += 1
                    continue
                }
                if inSingle {
                    if ch == "'" {
                        if i + 1 < chars.count && chars[i + 1] == "'" {
                            i += 2
                            continue
                        }
                        inSingle = false
                    }
                    i += 1
                    continue
                }
                if ch == "\"" && canStartQuote(prev) {
                    inDouble = true
                } else if ch == "'" && canStartQuote(prev) {
                    inSingle = true
                } else if ch == "[" || ch == "{" {
                    depth += 1
                } else if ch == "]" || ch == "}" {
                    if depth > 0 { depth -= 1 }
                } else if ch == ":" && depth == 0 {
                    let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
                    if next == nil || next == " " || next == "\t" {
                        let key = String(chars[0..<i]).trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
                        let value = String(chars[(i + 1)...]).trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
                        return (key, value)
                    }
                }
                i += 1
            }
            return nil
        }

        // MARK: 块序列

        func isSequenceMarker(_ content: String) -> Bool {
            content == "-" || content.hasPrefix("- ") || content.hasPrefix("-\t")
        }

        func sequenceRest(_ content: String) -> String {
            guard content.hasPrefix("-") else { return "" }
            return String(content.dropFirst()).trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        }

        mutating func parseSequence(indent: Int, firstInline: LineInfo? = nil) throws -> JSONValue {
            var items: [JSONValue] = []
            var pending = firstInline
            while true {
                let info: LineInfo
                if let pendingInfo = pending {
                    pending = nil
                    info = pendingInfo
                } else {
                    skipIgnorable()
                    guard index < lines.count else { break }
                    let candidate = try lineInfo(lines[index], number: index + 1)
                    guard candidate.indent == indent, isSequenceMarker(candidate.content) else { break }
                    index += 1
                    info = candidate
                }
                guard isSequenceMarker(info.content) else { break }
                let rest = sequenceRest(info.content)
                let offset = info.content.count - rest.count
                let itemIndent = indent + offset
                let item = try parseSequenceItem(rest: rest, seqIndent: indent, itemIndent: itemIndent, line: info.number)
                items.append(item)
                skipIgnorable()
                if index < lines.count {
                    let next = try lineInfo(lines[index], number: index + 1)
                    if !next.content.isEmpty && next.indent > indent {
                        throw error("意外的缩进", line: next.number, column: next.indent + 1)
                    }
                }
            }
            return .array(items)
        }

        mutating func parseSequenceItem(rest: String, seqIndent: Int, itemIndent: Int, line: Int) throws -> JSONValue {
            if rest.isEmpty {
                skipIgnorable()
                guard index < lines.count else { return .null }
                let next = try lineInfo(lines[index], number: index + 1)
                if next.content.isEmpty { return .null }
                if next.indent > seqIndent {
                    return try parseNode(indent: next.indent)
                }
                return .null
            }
            if isSequenceMarker(rest) {
                let synthetic = LineInfo(number: line, indent: itemIndent, content: rest, raw: rest)
                return try parseSequence(indent: itemIndent, firstInline: synthetic)
            }
            if let first = rest.first, first == "|" || first == ">" {
                return try parseBlockScalar(header: rest, parentIndent: seqIndent, line: line)
            }
            if try splitMappingEntry(rest, line: line) != nil {
                return try parseMapping(indent: itemIndent, firstEntry: (rest, line))
            }
            return try parseInlineValue(rest, line: line, columnHint: itemIndent + 1)
        }

        // MARK: 行内值

        mutating func parseInlineValue(_ raw: String, line: Int, columnHint: Int) throws -> JSONValue {
            let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
            if trimmed.isEmpty { return .null }
            let chars = Array(trimmed)
            if let first = chars.first, first == "[" || first == "{" {
                return try parseFlowValue(trimmed, line: line, columnHint: columnHint)
            }
            if let first = chars.first, first == "\"" || first == "'" {
                let parsed = try YAMLJSONSupport.parseQuoted(chars, start: 0, line: line, columnBase: columnHint)
                let remainder = String(chars[parsed.end...]).trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
                if !remainder.isEmpty {
                    throw error("引号字符串之后存在多余内容", line: line, column: columnHint + parsed.end)
                }
                return .string(parsed.value)
            }
            if let first = chars.first, first == "|" || first == ">" {
                throw error("块标量只能作为独立的值或映射的值使用", line: line, column: columnHint)
            }
            return YAMLJSONSupport.scalarFromPlain(trimmed)
        }

        func parseFlowValue(_ text: String, line: Int, columnHint: Int) throws -> JSONValue {
            var flow = FlowParser(text, line: line, columnBase: columnHint)
            return try flow.parse()
        }

        // MARK: 块标量

        func parseBlockHeader(_ text: String) -> BlockHeader? {
            let chars = Array(text)
            guard let first = chars.first, first == "|" || first == ">" else { return nil }
            var chomp: BlockHeader.Chomp = .clip
            var chompSeen = false
            var explicit: Int? = nil
            var i = 1
            while i < chars.count {
                let ch = chars[i]
                if ch == "-" {
                    if chompSeen { return nil }
                    chompSeen = true
                    chomp = .strip
                } else if ch == "+" {
                    if chompSeen { return nil }
                    chompSeen = true
                    chomp = .keep
                } else if let digit = ch.wholeNumberValue, digit >= 1 && digit <= 9 {
                    if explicit != nil { return nil }
                    explicit = digit
                } else {
                    return nil
                }
                i += 1
            }
            return BlockHeader(isFolded: first == ">", chomp: chomp, explicitIndent: explicit)
        }

        mutating func parseBlockScalar(header text: String, parentIndent: Int, line: Int) throws -> JSONValue {
            guard let header = parseBlockHeader(text) else {
                throw error("无效的块标量头：\(text)", line: line, column: parentIndent + 1)
            }
            var contentIndent: Int? = nil
            if let explicit = header.explicitIndent {
                contentIndent = parentIndent + explicit
            } else {
                var j = index
                while j < lines.count {
                    let raw = lines[j]
                    if raw.trimmingCharacters(in: .whitespaces).isEmpty {
                        j += 1
                        continue
                    }
                    let chars = Array(raw)
                    var indent = 0
                    while indent < chars.count && chars[indent] == " " { indent += 1 }
                    if indent < chars.count && chars[indent] == "\t" {
                        if indent <= parentIndent { break }
                        throw error("缩进中不能使用 Tab", line: j + 1, column: indent + 1)
                    }
                    if indent <= parentIndent { break }
                    contentIndent = indent
                    break
                }
            }
            guard let contentIndent else {
                return .string("")
            }

            var contentLines: [String] = []
            while index < lines.count {
                let raw = lines[index]
                let chars = Array(raw)
                let isBlank = chars.allSatisfy { $0 == " " || $0 == "\t" }
                if isBlank {
                    contentLines.append("")
                    index += 1
                    continue
                }
                var indent = 0
                while indent < chars.count && chars[indent] == " " { indent += 1 }
                if indent < contentIndent { break }
                if indent < chars.count && chars[indent] == "\t" {
                    throw error("缩进中不能使用 Tab", line: index + 1, column: indent + 1)
                }
                contentLines.append(String(chars[contentIndent...]))
                index += 1
            }

            let rawText: String
            if header.isFolded {
                rawText = foldBlockLines(contentLines)
            } else {
                rawText = contentLines.map { $0 + "\n" }.joined()
            }
            return .string(applyChomp(rawText, chomp: header.chomp))
        }

        func applyChomp(_ text: String, chomp: BlockHeader.Chomp) -> String {
            switch chomp {
            case .keep:
                return text
            case .strip:
                var result = text
                while result.hasSuffix("\n") { result.removeLast() }
                return result
            case .clip:
                var result = text
                while result.hasSuffix("\n") { result.removeLast() }
                if result.isEmpty { return "" }
                return result + "\n"
            }
        }

        func foldBlockLines(_ inputLines: [String]) -> String {
            var content = inputLines
            var trailingBlanks = 0
            while let last = content.last, last.isEmpty {
                trailingBlanks += 1
                content.removeLast()
            }
            if content.isEmpty {
                return String(repeating: "\n", count: trailingBlanks)
            }
            var result = ""
            var i = 0
            var leadingBlanks = 0
            while i < content.count && content[i].isEmpty {
                leadingBlanks += 1
                i += 1
            }
            result += String(repeating: "\n", count: leadingBlanks)
            var firstLine = true
            var pendingBlanks = 0
            var previousMoreIndented = false
            while i < content.count {
                let line = content[i]
                if line.isEmpty {
                    pendingBlanks += 1
                    i += 1
                    continue
                }
                let moreIndented = line.first == " " || line.first == "\t"
                if firstLine {
                    result += line
                    firstLine = false
                } else if pendingBlanks > 0 {
                    result += String(repeating: "\n", count: pendingBlanks) + line
                } else if moreIndented || previousMoreIndented {
                    result += "\n" + line
                } else {
                    result += " " + line
                }
                previousMoreIndented = moreIndented
                pendingBlanks = 0
                i += 1
            }
            result += "\n"
            result += String(repeating: "\n", count: trailingBlanks)
            return result
        }
    }

    // MARK: - 流式集合解析

    struct FlowParser {
        let chars: [Character]
        var index: Int = 0
        let line: Int
        let columnBase: Int

        init(_ text: String, line: Int, columnBase: Int) {
            self.chars = Array(text)
            self.line = line
            self.columnBase = columnBase
        }

        func error(_ message: String) -> ParseError {
            ParseError(message: message, line: line, column: max(1, columnBase + index))
        }

        var current: Character? {
            index < chars.count ? chars[index] : nil
        }

        mutating func skipSpaces() {
            while let ch = current, ch == " " || ch == "\t" {
                index += 1
            }
        }

        mutating func parse() throws -> JSONValue {
            skipSpaces()
            let value = try parseValue()
            skipSpaces()
            if index < chars.count {
                throw error("流式集合之后存在多余内容")
            }
            return value
        }

        mutating func parseValue() throws -> JSONValue {
            skipSpaces()
            guard let ch = current else {
                throw error("意外的输入结束：期望一个值")
            }
            if ch == "[" { return try parseArray() }
            if ch == "{" { return try parseObject() }
            if ch == "\"" || ch == "'" {
                let parsed = try YAMLJSONSupport.parseQuoted(chars, start: index, line: line, columnBase: columnBase)
                index = parsed.end
                return .string(parsed.value)
            }
            let start = index
            while let c = current {
                if c == "," || c == "]" || c == "}" || c == "[" || c == "{" { break }
                if c == ":" {
                    let next: Character? = index + 1 < chars.count ? chars[index + 1] : nil
                    if next == nil || next == " " || next == "\t" || next == "," || next == "]" || next == "}" { break }
                }
                index += 1
            }
            let text = String(chars[start..<index]).trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
            if text.isEmpty {
                throw error("意外的字符 '\(ch)'")
            }
            return YAMLJSONSupport.scalarFromPlain(text)
        }

        mutating func parseArray() throws -> JSONValue {
            index += 1 // [
            var items: [JSONValue] = []
            skipSpaces()
            if current == "]" {
                index += 1
                return .array(items)
            }
            while true {
                let value = try parseValue()
                items.append(value)
                skipSpaces()
                guard let ch = current else {
                    throw error("流式序列未闭合：期望 ']'")
                }
                if ch == "," {
                    index += 1
                    skipSpaces()
                    if current == "]" {
                        index += 1
                        break
                    }
                    continue
                }
                if ch == "]" {
                    index += 1
                    break
                }
                throw error("期望 ',' 或 ']'")
            }
            return .array(items)
        }

        mutating func parseObject() throws -> JSONValue {
            index += 1 // {
            var entries: [JSONMember] = []
            skipSpaces()
            if current == "}" {
                index += 1
                return .object(entries)
            }
            while true {
                skipSpaces()
                guard let ch = current else {
                    throw error("流式映射未闭合：期望 '}'")
                }
                let key: String
                if ch == "\"" || ch == "'" {
                    let parsed = try YAMLJSONSupport.parseQuoted(chars, start: index, line: line, columnBase: columnBase)
                    key = parsed.value
                    index = parsed.end
                } else {
                    let start = index
                    while let c = current {
                        if c == ":" || c == "," || c == "}" || c == "]" || c == "[" || c == "{" { break }
                        index += 1
                    }
                    let text = String(chars[start..<index]).trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
                    if text.isEmpty {
                        throw error("流式映射的键不能为空")
                    }
                    key = text
                }
                skipSpaces()
                guard current == ":" else {
                    throw error("期望 ':'")
                }
                index += 1
                skipSpaces()
                let value: JSONValue
                if current == "," || current == "}" {
                    value = .null
                } else {
                    value = try parseValue()
                }
                entries.append(JSONMember(key: key, value: value))
                skipSpaces()
                guard let separator = current else {
                    throw error("流式映射未闭合：期望 '}'")
                }
                if separator == "," {
                    index += 1
                    skipSpaces()
                    if current == "}" {
                        index += 1
                        break
                    }
                    continue
                }
                if separator == "}" {
                    index += 1
                    break
                }
                throw error("期望 ',' 或 '}'")
            }
            return .object(entries)
        }
    }
}
