import Foundation

// MARK: - YAML 子集解析器实现

extension YAMLToJSONLogic {

    /// 源码中的一行；`start`、`end` 是标量下标，不含换行符。
    struct SourceLine {
        let number: Int
        let start: Int
        let end: Int
    }

    /// 按 Unicode 标量遍历：按 Character 遍历时，引号会与其后的组合字符并成一个字符而认不出来。
    struct Parser {
        /// 缩进以下标差计算，`content` 是首个非空白标量的下标。
        private struct ContentLine {
            let source: SourceLine
            let content: Int

            var indent: Int { content - source.start }
        }

        private let scalars: [Unicode.Scalar]
        private let lines: [SourceLine]
        /// 下一个待消费的行。
        private var index = 0
        private var depth = 0

        init(_ input: String) {
            scalars = Array(input.unicodeScalars)
            lines = Self.splitLines(scalars)
        }

        private static func splitLines(_ scalars: [Unicode.Scalar]) -> [SourceLine] {
            var lines: [SourceLine] = []
            var start = scalars.first == "\u{FEFF}" ? 1 : 0
            var position = start
            while position < scalars.count {
                let scalar = scalars[position]
                guard scalar == "\n" || scalar == "\r" else {
                    position += 1
                    continue
                }
                lines.append(SourceLine(number: lines.count + 1, start: start, end: position))
                let isCRLF = scalar == "\r" && position + 1 < scalars.count && scalars[position + 1] == "\n"
                position += isCRLF ? 2 : 1
                start = position
            }
            if start < scalars.count {
                lines.append(SourceLine(number: lines.count + 1, start: start, end: scalars.count))
            }
            return lines
        }

        private func error(_ message: String, _ line: SourceLine, at position: Int) -> ParseError {
            ParseError(message: message, line: line.number, column: position - line.start + 1)
        }

        // MARK: 标量级判断

        private func isBlank(_ position: Int, _ line: SourceLine) -> Bool {
            position >= line.end || YAMLJSONSupport.isBlank(scalars[position])
        }

        private func skipBlanks(from position: Int, _ line: SourceLine) -> Int {
            var position = position
            while position < line.end, YAMLJSONSupport.isBlank(scalars[position]) { position += 1 }
            return position
        }

        /// 行尾，或前面有空白的 `#` 注释。
        private func isEndOfContent(_ position: Int, _ line: SourceLine) -> Bool {
            guard position < line.end else { return true }
            return scalars[position] == "#"
                && (position == line.start || YAMLJSONSupport.isBlank(scalars[position - 1]))
        }

        private func isSequenceMarker(_ position: Int, _ line: SourceLine) -> Bool {
            scalars[position] == "-" && isBlank(position + 1, line)
        }

        private func isDocumentMarker(_ marker: Unicode.Scalar, _ line: ContentLine) -> Bool {
            line.indent == 0
                && line.source.end - line.content >= 3
                && scalars[line.content..<line.content + 3].allSatisfy { $0 == marker }
                && isBlank(line.content + 3, line.source)
        }

        private func text(_ start: Int, _ end: Int) -> String {
            YAMLJSONSupport.text(scalars[start..<end])
        }

        /// 去掉区间末尾的空格与 Tab。
        private func trimmedText(_ start: Int, _ end: Int) -> String {
            var end = end
            while end > start, YAMLJSONSupport.isBlank(scalars[end - 1]) { end -= 1 }
            return text(start, end)
        }

        // MARK: 行工具

        /// 跳过空行与注释行，返回下一个有内容的行但不消费它。
        private mutating func peekLine() throws -> ContentLine? {
            while index < lines.count {
                let line = lines[index]
                var content = line.start
                while content < line.end, scalars[content] == " " { content += 1 }
                let first = skipBlanks(from: content, line)
                if first < line.end, scalars[first] != "#" {
                    guard first == content else { throw error("缩进中不能使用 Tab", line, at: content) }
                    return ContentLine(source: line, content: content)
                }
                index += 1
            }
            return nil
        }

        private mutating func enterCollection(_ line: SourceLine, at position: Int) throws {
            depth += 1
            guard depth <= JSONDocument.maxDepth else {
                throw error("嵌套超过 \(JSONDocument.maxDepth) 层", line, at: position)
            }
        }

        private func checkUnique(_ key: String, in keys: inout Set<ExactKey>, _ line: SourceLine, at position: Int) throws {
            guard keys.insert(ExactKey(key)).inserted else { throw error("重复的键：\(key)", line, at: position) }
        }

        // MARK: 文档

        mutating func parseDocument() throws -> JSONValue {
            if let line = try peekLine() {
                if scalars[line.content] == "%", line.indent == 0 {
                    throw error("不支持 YAML 指令", line.source, at: line.content)
                }
                if isDocumentMarker("-", line) {
                    guard isEndOfContent(skipBlanks(from: line.content + 3, line.source), line.source) else {
                        throw error("不支持 '---' 后跟内容的写法", line.source, at: line.content)
                    }
                    index += 1
                }
            }
            guard let first = try peekLine() else { return .null }
            if isDocumentMarker("-", first) { throw error("不支持多文档 YAML", first.source, at: first.content) }
            let isEmptyDocument = isDocumentMarker(".", first)
            let value = isEmptyDocument ? .null : try parseBlockNode(first.source, at: first.content, parentIndent: 0)
            try expectDocumentEnd()
            return value
        }

        private mutating func expectDocumentEnd() throws {
            guard let line = try peekLine() else { return }
            if isDocumentMarker("-", line) {
                throw error("不支持多文档 YAML", line.source, at: line.content)
            }
            guard isDocumentMarker(".", line) else {
                let rest = trimmedText(line.content, line.source.end)
                let preview = rest.count <= 24 ? rest : rest.prefix(24) + "…"
                throw error("意外的内容：\(preview)", line.source, at: line.content)
            }
            index += 1
            if let trailing = try peekLine() {
                throw error("文档结束标记 '...' 之后存在内容", trailing.source, at: trailing.content)
            }
        }

        // MARK: 块节点

        /// 解析从 `position` 开始的节点。进入时 `index` 指向 `line`，返回时指向节点之后的行。
        /// `parentIndent` 是所在集合的缩进，块标量的内容必须比它更深。
        private mutating func parseBlockNode(_ line: SourceLine, at position: Int, parentIndent: Int) throws -> JSONValue {
            if isSequenceMarker(position, line) {
                return try parseSequence(line, at: position)
            }
            if let entry = try scanKey(line, at: position) {
                return try parseMapping(line, at: position, firstEntry: entry)
            }
            return try parseInlineNode(line, at: position, parentIndent: parentIndent)
        }

        private mutating func parseSequence(_ firstLine: SourceLine, at firstPosition: Int) throws -> JSONValue {
            try enterCollection(firstLine, at: firstPosition)
            defer { depth -= 1 }
            let indent = firstPosition - firstLine.start
            var items: [JSONValue] = []
            var line = firstLine
            var marker = firstPosition
            while true {
                let content = skipBlanks(from: marker + 1, line)
                if isEndOfContent(content, line) {
                    index += 1
                    items.append(try parseNestedNode(deeperThan: indent) ?? .null)
                } else {
                    items.append(try parseBlockNode(line, at: content, parentIndent: indent))
                }
                guard let next = try peekLine() else { break }
                if next.indent > indent { throw error("意外的缩进", next.source, at: next.content) }
                guard next.indent == indent, isSequenceMarker(next.content, next.source) else { break }
                line = next.source
                marker = next.content
            }
            return .array(items)
        }

        private mutating func parseMapping(
            _ firstLine: SourceLine,
            at firstPosition: Int,
            firstEntry: (key: String, end: Int)
        ) throws -> JSONValue {
            try enterCollection(firstLine, at: firstPosition)
            defer { depth -= 1 }
            let indent = firstPosition - firstLine.start
            var members: [JSONMember] = []
            var keys: Set<ExactKey> = []
            var line = firstLine
            var position = firstPosition
            var entry = firstEntry
            while true {
                try checkUnique(entry.key, in: &keys, line, at: position)
                let value = try parseMappingValue(line, at: skipBlanks(from: entry.end, line), indent: indent)
                members.append(JSONMember(key: entry.key, value: value))
                guard let next = try peekLine(), next.indent >= indent else { break }
                if next.indent > indent { throw error("意外的缩进", next.source, at: next.content) }
                if isDocumentMarker("-", next) || isDocumentMarker(".", next)
                    || isSequenceMarker(next.content, next.source) { break }
                guard let nextEntry = try scanKey(next.source, at: next.content) else {
                    throw error("期望键值对（缺少 ':'）", next.source, at: next.content)
                }
                line = next.source
                position = next.content
                entry = nextEntry
            }
            return .object(members)
        }

        private mutating func parseMappingValue(_ line: SourceLine, at position: Int, indent: Int) throws -> JSONValue {
            guard isEndOfContent(position, line) else {
                return try parseInlineNode(line, at: position, parentIndent: indent)
            }
            index += 1
            if let nested = try parseNestedNode(deeperThan: indent) { return nested }
            // 映射的值允许是与键同缩进的序列
            if let next = try peekLine(), next.indent == indent, isSequenceMarker(next.content, next.source) {
                return try parseSequence(next.source, at: next.content)
            }
            return .null
        }

        private mutating func parseNestedNode(deeperThan indent: Int) throws -> JSONValue? {
            guard let next = try peekLine(), next.indent > indent else { return nil }
            return try parseBlockNode(next.source, at: next.content, parentIndent: indent)
        }

        /// 若 `position` 处是映射条目，返回键与冒号之后的下标。
        private func scanKey(_ line: SourceLine, at position: Int) throws -> (key: String, end: Int)? {
            switch scalars[position] {
            case "[", "{", "|", ">":
                return nil
            case "\"", "'":
                let quoted = try parseQuoted(line, at: position)
                let colon = skipBlanks(from: quoted.end, line)
                guard colon < line.end, scalars[colon] == ":" else { return nil }
                return (quoted.value, colon + 1)
            default:
                try checkPlainStart(line, at: position)
                var end = position
                while !isEndOfContent(end, line) {
                    if scalars[end] == ":", isBlank(end + 1, line) {
                        return (trimmedText(position, end), end + 1)
                    }
                    end += 1
                }
                return nil
            }
        }

        // MARK: 单行节点

        private mutating func parseInlineNode(_ line: SourceLine, at position: Int, parentIndent: Int) throws -> JSONValue {
            index += 1
            switch scalars[position] {
            case "|", ">":
                return .string(try parseBlockScalar(line, at: position, parentIndent: parentIndent))
            case "[", "{":
                var end = position
                let value = try parseFlowValue(line, &end)
                try expectEndOfLine(line, after: end, "流式集合之后存在多余内容")
                return value
            case "\"", "'":
                let quoted = try parseQuoted(line, at: position)
                try expectEndOfLine(line, after: quoted.end, "引号字符串之后存在多余内容")
                return .string(quoted.value)
            default:
                try checkPlainStart(line, at: position)
                var end = position
                while !isEndOfContent(end, line) {
                    if scalars[end] == ":", isBlank(end + 1, line) {
                        throw error("纯量中不能出现后跟空白的 ':'，请给值加引号", line, at: end)
                    }
                    end += 1
                }
                return YAMLJSONSupport.scalarFromPlain(trimmedText(position, end))
            }
        }

        private func expectEndOfLine(_ line: SourceLine, after position: Int, _ message: String) throws {
            let rest = skipBlanks(from: position, line)
            guard isEndOfContent(rest, line) else { throw error(message, line, at: rest) }
        }

        private func parseQuoted(_ line: SourceLine, at position: Int) throws -> (value: String, end: Int) {
            try YAMLJSONSupport.parseQuoted(scalars, start: position, line: line)
        }

        /// 纯量不能以指示符开头；其中锚点、别名、标签是合法 YAML，但超出本子集。
        private func checkPlainStart(_ line: SourceLine, at position: Int) throws {
            let scalar = scalars[position]
            switch scalar {
            case "&": throw error("不支持锚点", line, at: position)
            case "*": throw error("不支持别名", line, at: position)
            case "!": throw error("不支持标签", line, at: position)
            case "@", "`", "%", ",", "]", "}":
                throw error("意外的字符 '\(scalar)'", line, at: position)
            case "?" where isBlank(position + 1, line):
                throw error("不支持 '?' 显式键", line, at: position)
            case "-" where isBlank(position + 1, line):
                throw error("此处不能使用块序列", line, at: position)
            default:
                break
            }
        }

        // MARK: 流式集合

        private func isFlowIndicator(_ scalar: Unicode.Scalar) -> Bool {
            scalar == "," || scalar == "[" || scalar == "]" || scalar == "{" || scalar == "}"
        }

        /// 跳过空白后返回当前标量；行尾与注释返回 nil。
        private func flowScalar(_ line: SourceLine, _ position: inout Int) -> Unicode.Scalar? {
            position = skipBlanks(from: position, line)
            return isEndOfContent(position, line) ? nil : scalars[position]
        }

        private mutating func parseFlowValue(_ line: SourceLine, _ position: inout Int) throws -> JSONValue {
            guard let first = flowScalar(line, &position) else {
                throw error("意外的输入结束：期望一个值", line, at: position)
            }
            switch first {
            case "[":
                return try parseFlowSequence(line, &position)
            case "{":
                return try parseFlowMapping(line, &position)
            case "\"", "'":
                let quoted = try parseQuoted(line, at: position)
                position = quoted.end
                return .string(quoted.value)
            default:
                return YAMLJSONSupport.scalarFromPlain(try parseFlowPlain(line, &position))
            }
        }

        private func parseFlowPlain(_ line: SourceLine, _ position: inout Int) throws -> String {
            let start = position
            try checkPlainStart(line, at: start)
            while !isEndOfContent(position, line), !isFlowIndicator(scalars[position]) {
                if scalars[position] == ":",
                   isBlank(position + 1, line) || isFlowIndicator(scalars[position + 1]) { break }
                position += 1
            }
            guard position > start else { throw error("意外的字符 '\(scalars[start])'", line, at: start) }
            return trimmedText(start, position)
        }

        private mutating func parseFlowSequence(_ line: SourceLine, _ position: inout Int) throws -> JSONValue {
            try enterCollection(line, at: position)
            defer { depth -= 1 }
            position += 1
            var items: [JSONValue] = []
            while flowScalar(line, &position) != "]" {
                items.append(try parseFlowValue(line, &position))
                let separator = flowScalar(line, &position)
                if separator == "," {
                    position += 1
                } else if separator != "]" {
                    throw error(separator == nil ? "流式序列未闭合：期望 ']'" : "期望 ',' 或 ']'", line, at: position)
                }
            }
            position += 1
            return .array(items)
        }

        private mutating func parseFlowMapping(_ line: SourceLine, _ position: inout Int) throws -> JSONValue {
            try enterCollection(line, at: position)
            defer { depth -= 1 }
            position += 1
            var members: [JSONMember] = []
            var keys: Set<ExactKey> = []
            while let first = flowScalar(line, &position), first != "}" {
                let start = position
                let key: String
                if first == "\"" || first == "'" {
                    let quoted = try parseQuoted(line, at: position)
                    key = quoted.value
                    position = quoted.end
                } else {
                    key = try parseFlowPlain(line, &position)
                }
                try checkUnique(key, in: &keys, line, at: start)
                members.append(JSONMember(key: key, value: try parseFlowMappingValue(line, &position)))
                let separator = flowScalar(line, &position)
                if separator == "," {
                    position += 1
                } else if separator != "}" {
                    throw error(separator == nil ? "流式映射未闭合：期望 '}'" : "期望 ',' 或 '}'", line, at: position)
                }
            }
            guard position < line.end, scalars[position] == "}" else {
                throw error("流式映射未闭合：期望 '}'", line, at: position)
            }
            position += 1
            return .object(members)
        }

        /// 键后没有冒号，或冒号后没有内容时，值为 null。
        private mutating func parseFlowMappingValue(_ line: SourceLine, _ position: inout Int) throws -> JSONValue {
            guard flowScalar(line, &position) == ":" else { return .null }
            position += 1
            let next = flowScalar(line, &position)
            return next == "," || next == "}" ? .null : try parseFlowValue(line, &position)
        }

        // MARK: 块标量

        private enum Chomping {
            case clip
            case strip
            case keep
        }

        private mutating func parseBlockScalar(_ line: SourceLine, at start: Int, parentIndent: Int) throws -> String {
            var chomping: Chomping?
            var explicitIndent: Int?
            var position = start + 1
            header: while position < line.end {
                switch scalars[position] {
                case "-" where chomping == nil: chomping = .strip
                case "+" where chomping == nil: chomping = .keep
                case "1"..."9" where explicitIndent == nil: explicitIndent = Int(scalars[position].value) - 0x30
                default: break header
                }
                position += 1
            }
            guard isBlank(position, line), isEndOfContent(skipBlanks(from: position, line), line) else {
                throw error("无效的块标量头：\(trimmedText(start, line.end))", line, at: start)
            }

            let content = readBlockLines(
                indent: explicitIndent.map { parentIndent + $0 } ?? detectBlockIndent(parentIndent: parentIndent),
                isExplicit: explicitIndent != nil
            )
            let lastFilled = content.lastIndex { !$0.isEmpty }
            let trailingBreaks = String(repeating: "\n", count: content.count - 1 - (lastFilled ?? -1))
            guard let lastFilled else { return chomping == .keep ? trailingBreaks : "" }

            // 逐行拼到 String 上：UnicodeScalarView.append(contentsOf:) 每次都搬动已有内容，行数多时是平方级
            var result = ""
            if scalars[start] == ">" {
                appendFolded(content[...lastFilled], to: &result)
            } else {
                for (offset, range) in content[...lastFilled].enumerated() {
                    if offset > 0 { result += "\n" }
                    result += YAMLJSONSupport.text(scalars[range])
                }
            }
            switch chomping {
            case .strip: return result
            case nil, .clip: return result + "\n"
            case .keep: return result + "\n" + trailingBreaks
            }
        }

        /// 首个非空行的缩进；没有内容行时返回 nil。
        private func detectBlockIndent(parentIndent: Int) -> Int? {
            for line in lines[index...] {
                var position = line.start
                while position < line.end, scalars[position] == " " { position += 1 }
                if position == line.end { continue }
                if position - line.start > parentIndent { return position - line.start }
                if skipBlanks(from: position, line) < line.end { return nil }
            }
            return nil
        }

        /// 读取块标量的各行，返回去掉缩进后的标量区间；`indent` 为 nil 时只读取空白行。
        /// 缩进靠探测得出时，首个非空行之前的空白行一律算空行。
        private mutating func readBlockLines(indent: Int?, isExplicit: Bool) -> [Range<Int>] {
            var content: [Range<Int>] = []
            var hasText = isExplicit
            while index < lines.count {
                let line = lines[index]
                let limit = indent.map { min(line.start + $0, line.end) } ?? line.end
                var position = line.start
                while position < limit, scalars[position] == " " { position += 1 }
                let reachesIndent = indent.map { position - line.start == $0 } ?? false
                let isAllSpaces = scalars[position..<line.end].allSatisfy { $0 == " " }
                if reachesIndent, hasText || !isAllSpaces {
                    content.append(position..<line.end)
                    hasText = true
                } else if skipBlanks(from: position, line) == line.end {
                    content.append(line.end..<line.end)
                } else {
                    break
                }
                index += 1
            }
            return content
        }

        /// 折叠：相邻两行以空格连接，空行转为换行；以空白开头的行两侧的换行全部保留。
        private func appendFolded(_ content: ArraySlice<Range<Int>>, to result: inout String) {
            var previousKeepsBreaks: Bool?
            var blankCount = 0
            for range in content {
                guard !range.isEmpty else {
                    blankCount += 1
                    continue
                }
                let keepsBreaks = YAMLJSONSupport.isBlank(scalars[range.lowerBound])
                var breaks = blankCount
                if let previousKeepsBreaks {
                    if keepsBreaks || previousKeepsBreaks {
                        breaks += 1
                    } else if blankCount == 0 {
                        result += " "
                    }
                }
                result += String(repeating: "\n", count: breaks) + YAMLJSONSupport.text(scalars[range])
                previousKeepsBreaks = keepsBreaks
                blankCount = 0
            }
        }
    }
}
