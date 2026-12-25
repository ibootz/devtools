import Foundation

/// 比较粒度。
enum TextDiffGranularity: String, CaseIterable, Identifiable {
    case character
    case word
    case line

    var id: String { rawValue }

    var title: String {
        switch self {
        case .character: return "字符"
        case .word: return "单词"
        case .line: return "行"
        }
    }
}

enum TextDiffOperation: Equatable {
    case equal
    case delete
    case insert
}

/// 连续的差异片段。同一侧（原始/新）的 equal + delete 或 equal + insert 拼接后等于对应原文。
struct DiffSegment: Equatable {
    let operation: TextDiffOperation
    let text: String
}

struct TextDiffResult: Equatable {
    let segments: [DiffSegment]
    /// 行级 unified diff 文本；两段文本逐字节一致时为空字符串。
    let unifiedDiff: String
    /// 删除的 token 数（粒度为字符/单词/行时分别是字符数/词数/行数）。
    let removedCount: Int
    /// 新增的 token 数。
    let addedCount: Int

    var isIdentical: Bool { addedCount == 0 && removedCount == 0 }
}

/// 纯逻辑：按字符 / 单词 / 行比较两段文本，并生成行级 unified diff。
enum TextDiffLogic {

    // MARK: - 入口

    static func diff(old: String, new: String, granularity: TextDiffGranularity) -> TextDiffResult {
        let oldSource = TextDiffSource(old)
        let newSource = TextDiffSource(new)
        guard oldSource.bytes != newSource.bytes else {
            let segments = old.isEmpty ? [] : [DiffSegment(operation: .equal, text: old)]
            return TextDiffResult(segments: segments, unifiedDiff: "", removedCount: 0, addedCount: 0)
        }

        let oldOffsets = oldSource.offsets(granularity)
        let newOffsets = newSource.offsets(granularity)
        let matches = TextDiffAligner.align(oldSource, oldOffsets, newSource, newOffsets, granularity: granularity)

        var segments: [DiffSegment] = []
        func append(_ operation: TextDiffOperation, _ source: TextDiffSource, _ offsets: [Int32], _ tokens: Range<Int>) {
            guard !tokens.isEmpty else { return }
            let bytes = Int(offsets[tokens.lowerBound])..<Int(offsets[tokens.upperBound])
            segments.append(DiffSegment(operation: operation, text: source.string(bytes)))
        }
        var removed = 0
        var added = 0
        var oldNext = 0
        var newNext = 0
        for match in matches + [TextDiffMatch(old: oldOffsets.count - 1, new: newOffsets.count - 1, count: 0)] {
            append(.delete, oldSource, oldOffsets, oldNext..<match.old)
            append(.insert, newSource, newOffsets, newNext..<match.new)
            append(.equal, oldSource, oldOffsets, match.old..<(match.old + match.count))
            removed += match.old - oldNext
            added += match.new - newNext
            oldNext = match.old + match.count
            newNext = match.new + match.count
        }

        return TextDiffResult(
            segments: segments,
            unifiedDiff: unifiedDiff(old: old, new: new),
            removedCount: removed,
            addedCount: added
        )
    }

    // MARK: - 分词

    /// 各粒度的 token 依次拼接都等于原文。
    static func tokens(_ text: String, granularity: TextDiffGranularity) -> [String] {
        let source = TextDiffSource(text)
        let offsets = source.offsets(granularity)
        return zip(offsets, offsets.dropFirst()).map { source.string(Int($0)..<Int($1)) }
    }

    /// 行 token：以 `\n` 结尾（`\r\n` 整体留在行尾），末行可以没有换行符。
    static func lineTokens(_ text: String) -> [String] {
        tokens(text, granularity: .line)
    }

    /// 单词 token：连续字母/数字/下划线为一个词，连续空白为一个 token，其余标点各占一个 token，
    /// CJK 表意文字逐字成词。
    static func wordTokens(_ text: String) -> [String] {
        tokens(text, granularity: .word)
    }

    // MARK: - Unified Diff（行级）

    /// 按行拆分（去掉换行符）；空串返回空数组，保留中间的空行。
    static func splitLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    /// 生成行级 unified diff；两段文本的行完全一致时返回空字符串，输出以换行结尾。
    ///
    /// 只有一侧末尾缺换行符时，这一差异也是改动，用标准标记 `\ No newline at end of file` 表示；
    /// 两侧都缺、或另一侧为空文本时不输出该标记。
    static func unifiedDiff(
        old: String,
        new: String,
        oldLabel: String = "Original",
        newLabel: String = "Modified",
        context: Int = 3
    ) -> String {
        func lacksNewline(_ text: String) -> Bool { !text.isEmpty && text.utf8.last != 0x0A }
        let marksMissingNewline = !old.isEmpty && !new.isEmpty && lacksNewline(old) != lacksNewline(new)
        func source(_ text: String) -> TextDiffSource {
            TextDiffSource(lacksNewline(text) && !marksMissingNewline ? text + "\n" : text)
        }

        let oldSource = source(old)
        let newSource = source(new)
        guard oldSource.bytes != newSource.bytes else { return "" }
        let oldLines = oldSource.lineOffsets()
        let newLines = newSource.lineOffsets()
        let matches = TextDiffAligner.align(oldSource, oldLines, newSource, newLines, granularity: .line)
        let whole = TextDiffAligner.Block(old: 0..<(oldLines.count - 1), new: 0..<(newLines.count - 1))
        let changes = TextDiffAligner.gaps(between: matches, in: whole)

        var output = Array("--- \(oldLabel)\n+++ \(newLabel)\n".utf8)
        func append(_ mark: Character, _ source: TextDiffSource, _ offsets: [Int32], _ lines: Range<Int>) {
            for line in lines {
                output.append(mark.asciiValue!)
                output += source.bytes[Int(offsets[line])..<Int(offsets[line + 1])]
                if output.last != 0x0A { output += Array("\n\\ No newline at end of file\n".utf8) }
            }
        }

        let context = max(0, context)
        var next = 0
        while next < changes.count {
            var last = next
            while last + 1 < changes.count,
                  changes[last + 1].old.lowerBound - changes[last].old.upperBound <= 2 * context {
                last += 1
            }
            let hunk = changes[next...last]
            let leading = min(context, changes[next].old.lowerBound)
            let trailing = min(context, whole.old.upperBound - changes[last].old.upperBound)
            let oldRange = (changes[next].old.lowerBound - leading)..<(changes[last].old.upperBound + trailing)
            let newRange = (changes[next].new.lowerBound - leading)..<(changes[last].new.upperBound + trailing)
            // 行数为 0 时，起始行号按约定写成前一行的行号。
            func position(_ range: Range<Int>) -> String {
                "\(range.isEmpty ? range.lowerBound : range.lowerBound + 1),\(range.count)"
            }
            output += Array("@@ -\(position(oldRange)) +\(position(newRange)) @@\n".utf8)
            var line = oldRange.lowerBound
            for change in hunk {
                append(" ", oldSource, oldLines, line..<change.old.lowerBound)
                append("-", oldSource, oldLines, change.old)
                append("+", newSource, newLines, change.new)
                line = change.old.upperBound
            }
            append(" ", oldSource, oldLines, line..<oldRange.upperBound)
            next = last + 1
        }
        return String(decoding: output, as: UTF8.self)
    }
}
