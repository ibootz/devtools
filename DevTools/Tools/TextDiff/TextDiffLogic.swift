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
    /// 行级 unified diff 文本；两段文本一致时为空字符串。
    let unifiedDiff: String
    /// 删除的 token 数（粒度为字符/单词/行时分别是字符数/词数/行数）。
    let removedCount: Int
    /// 新增的 token 数。
    let addedCount: Int

    var isIdentical: Bool { addedCount == 0 && removedCount == 0 }
}

/// 纯逻辑：Myers 最短编辑脚本差异（字符 / 单词 / 行），带性能上限与整段替换退化。
enum TextDiffLogic {

    /// 裁剪公共前后缀后，参与 Myers 计算的 token 总量上限。
    static let maxTokenTotal = 3000
    /// Myers 最大编辑距离上限；超过后退化为「整段删除 + 整段插入」。
    static let maxEditDistance = 800

    // MARK: - 入口

    static func diff(old: String, new: String, granularity: TextDiffGranularity) -> TextDiffResult {
        let oldTokens = tokens(old, granularity: granularity)
        let newTokens = tokens(new, granularity: granularity)
        let rawOps = rawDiff(oldTokens, newTokens)

        var added = 0
        var removed = 0
        for op in rawOps {
            switch op.operation {
            case .insert: added += 1
            case .delete: removed += 1
            case .equal: break
            }
        }

        return TextDiffResult(
            segments: merge(rawOps),
            unifiedDiff: unifiedDiff(old: old, new: new),
            removedCount: removed,
            addedCount: added
        )
    }

    // MARK: - 分词

    static func tokens(_ text: String, granularity: TextDiffGranularity) -> [String] {
        switch granularity {
        case .character:
            return text.map { String($0) }
        case .word:
            return wordTokens(text)
        case .line:
            return lineTokens(text)
        }
    }

    /// 行 token：保留换行符，拼接后等于原文。
    static func lineTokens(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var tokens: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ch == "\n" {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    /// 单词 token：连续字母/数字/下划线为一个词，连续空白为一个 token，其余标点各占一个 token，
    /// CJK 表意文字逐字成词。拼接后等于原文。
    static func wordTokens(_ text: String) -> [String] {
        enum Kind { case word, space, other }
        var tokens: [String] = []
        var buffer = ""
        var bufferKind: Kind?

        func flush() {
            if !buffer.isEmpty {
                tokens.append(buffer)
                buffer = ""
            }
            bufferKind = nil
        }

        for ch in text {
            let kind: Kind
            if isCJK(ch) {
                flush()
                tokens.append(String(ch))
                continue
            } else if ch.isLetter || ch.isNumber || ch == "_" {
                kind = .word
            } else if ch.isWhitespace {
                kind = .space
            } else {
                kind = .other
            }

            if kind == .other {
                flush()
                tokens.append(String(ch))
                continue
            }
            if bufferKind != kind {
                flush()
            }
            buffer.append(ch)
            bufferKind = kind
        }
        flush()
        return tokens
    }

    private static func isCJK(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else { return false }
        switch scalar.value {
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F:
            return true
        default:
            return false
        }
    }

    // MARK: - Myers 差异

    private struct RawOp {
        let operation: TextDiffOperation
        let text: String
    }

    private static func merge(_ ops: [RawOp]) -> [DiffSegment] {
        var segments: [DiffSegment] = []
        for op in ops {
            if let last = segments.last, last.operation == op.operation {
                segments[segments.count - 1] = DiffSegment(operation: last.operation, text: last.text + op.text)
            } else {
                segments.append(DiffSegment(operation: op.operation, text: op.text))
            }
        }
        return segments
    }

    /// 先裁剪公共前后缀；中段超限时退化为整段删除 + 整段插入。
    private static func rawDiff(_ a: [String], _ b: [String]) -> [RawOp] {
        var prefix = 0
        while prefix < a.count && prefix < b.count && a[prefix] == b[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < (a.count - prefix) && suffix < (b.count - prefix)
            && a[a.count - 1 - suffix] == b[b.count - 1 - suffix] {
            suffix += 1
        }

        var result: [RawOp] = []
        result.reserveCapacity(a.count + b.count)
        for i in 0..<prefix {
            result.append(RawOp(operation: .equal, text: a[i]))
        }

        let aMid = Array(a[prefix..<(a.count - suffix)])
        let bMid = Array(b[prefix..<(b.count - suffix)])

        if aMid.isEmpty {
            for token in bMid { result.append(RawOp(operation: .insert, text: token)) }
        } else if bMid.isEmpty {
            for token in aMid { result.append(RawOp(operation: .delete, text: token)) }
        } else if aMid.count + bMid.count > maxTokenTotal {
            for token in aMid { result.append(RawOp(operation: .delete, text: token)) }
            for token in bMid { result.append(RawOp(operation: .insert, text: token)) }
        } else if let ops = myers(aMid, bMid, maxD: maxEditDistance) {
            result.append(contentsOf: ops)
        } else {
            for token in aMid { result.append(RawOp(operation: .delete, text: token)) }
            for token in bMid { result.append(RawOp(operation: .insert, text: token)) }
        }

        for i in (a.count - suffix)..<a.count {
            result.append(RawOp(operation: .equal, text: a[i]))
        }
        return result
    }

    /// Myers O(ND) 最短编辑脚本；编辑距离超过 maxD 时返回 nil（调用方退化处理）。
    private static func myers(_ a: [String], _ b: [String], maxD: Int) -> [RawOp]? {
        let n = a.count
        let m = b.count
        if n == 0 { return b.map { RawOp(operation: .insert, text: $0) } }
        if m == 0 { return a.map { RawOp(operation: .delete, text: $0) } }

        let limit = min(maxD, n + m)
        let offset = limit
        var v = [Int](repeating: 0, count: 2 * limit + 1)
        var trace: [[Int]] = []
        trace.reserveCapacity(limit + 1)
        var foundD = -1

        outer: for d in 0...limit {
            trace.append(v) // trace[d] 保存 V(d-1)，供回溯使用
            var k = -d
            while k <= d {
                let idx = k + offset
                var x: Int
                if k == -d || (k != d && v[idx - 1] < v[idx + 1]) {
                    x = v[idx + 1]
                } else {
                    x = v[idx - 1] + 1
                }
                var y = x - k
                while x < n && y < m && a[x] == b[y] {
                    x += 1
                    y += 1
                }
                v[idx] = x
                if x >= n && y >= m {
                    foundD = d
                    break outer
                }
                k += 2
            }
        }
        guard foundD >= 0 else { return nil }

        var x = n
        var y = m
        var reversed: [RawOp] = []
        reversed.reserveCapacity(n + m)
        var d = foundD
        while d > 0 {
            let vPrev = trace[d]
            let k = x - y
            let prevK: Int
            if k == -d || (k != d && vPrev[k - 1 + offset] < vPrev[k + 1 + offset]) {
                prevK = k + 1
            } else {
                prevK = k - 1
            }
            let prevX = vPrev[prevK + offset]
            let prevY = prevX - prevK
            while x > prevX && y > prevY {
                x -= 1
                y -= 1
                reversed.append(RawOp(operation: .equal, text: a[x]))
            }
            if prevK == k + 1 {
                // 由 V(d-1)[k+1] 向下走一步：插入 b[prevY]
                reversed.append(RawOp(operation: .insert, text: b[prevY]))
            } else {
                // 由 V(d-1)[k-1] 向右走一步：删除 a[prevX]
                reversed.append(RawOp(operation: .delete, text: a[prevX]))
            }
            x = prevX
            y = prevY
            d -= 1
        }
        while x > 0 && y > 0 {
            x -= 1
            y -= 1
            reversed.append(RawOp(operation: .equal, text: a[x]))
        }
        return reversed.reversed()
    }

    // MARK: - Unified Diff（行级）

    private struct UnifiedLine {
        let kind: Character
        let text: String
        let oldLine: Int?
        let newLine: Int?
    }

    /// 按行拆分（去掉换行符）；空串返回空数组，保留中间的空行。
    static func splitLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    /// 生成行级 unified diff；两段文本的行完全一致时返回空字符串。
    /// 输出以换行结尾；不输出「\ No newline at end of file」标记。
    static func unifiedDiff(
        old: String,
        new: String,
        oldLabel: String = "Original",
        newLabel: String = "Modified",
        context: Int = 3
    ) -> String {
        let oldLines = splitLines(old)
        let newLines = splitLines(new)
        let ops = rawDiff(oldLines, newLines)

        var entries: [UnifiedLine] = []
        entries.reserveCapacity(ops.count)
        var oldNo = 1
        var newNo = 1
        for op in ops {
            switch op.operation {
            case .equal:
                entries.append(UnifiedLine(kind: " ", text: op.text, oldLine: oldNo, newLine: newNo))
                oldNo += 1
                newNo += 1
            case .delete:
                entries.append(UnifiedLine(kind: "-", text: op.text, oldLine: oldNo, newLine: nil))
                oldNo += 1
            case .insert:
                entries.append(UnifiedLine(kind: "+", text: op.text, oldLine: nil, newLine: newNo))
                newNo += 1
            }
        }

        let changed = entries.indices.filter { entries[$0].kind != " " }
        guard !changed.isEmpty else { return "" }

        let ctx = max(0, context)
        var hunks: [(Int, Int)] = []
        var hunkStart = max(0, changed[0] - ctx)
        var hunkEnd = min(entries.count, changed[0] + ctx + 1)
        for index in changed.dropFirst() {
            if index - ctx <= hunkEnd {
                hunkEnd = min(entries.count, index + ctx + 1)
            } else {
                hunks.append((hunkStart, hunkEnd))
                hunkStart = max(0, index - ctx)
                hunkEnd = min(entries.count, index + ctx + 1)
            }
        }
        hunks.append((hunkStart, hunkEnd))

        var output: [String] = ["--- \(oldLabel)", "+++ \(newLabel)"]
        for (start, end) in hunks {
            let slice = Array(entries[start..<end])
            let oldCount = slice.filter { $0.oldLine != nil }.count
            let newCount = slice.filter { $0.newLine != nil }.count

            let oldStart: Int
            if let firstOld = slice.compactMap(\.oldLine).first {
                oldStart = firstOld
            } else {
                oldStart = entries[0..<start].filter { $0.oldLine != nil }.count
            }
            let newStart: Int
            if let firstNew = slice.compactMap(\.newLine).first {
                newStart = firstNew
            } else {
                newStart = entries[0..<start].filter { $0.newLine != nil }.count
            }

            output.append("@@ -\(oldStart),\(oldCount) +\(newStart),\(newCount) @@")
            for entry in slice {
                output.append("\(entry.kind)\(entry.text)")
            }
        }
        return output.joined(separator: "\n") + "\n"
    }
}
