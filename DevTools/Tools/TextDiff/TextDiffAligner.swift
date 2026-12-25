import Foundation

/// 一段文本的 UTF-8 字节，以及按某粒度切分出的 token 边界。
///
/// 比较一律按字节进行：Swift 的 `String ==` 把规范等价的写法（`é` 与 `e` + 组合重音）视为相同，
/// 会把确有差异的文本判成一致。
struct TextDiffSource {
    let text: String
    let bytes: [UInt8]

    init(_ text: String) {
        var text = text
        text.makeContiguousUTF8()
        self.text = text
        self.bytes = Array(text.utf8)
    }

    /// token 边界（字节偏移），首项为 0、末项为字节总数；第 i 个 token 为 `[offsets[i], offsets[i + 1])`。
    func offsets(_ granularity: TextDiffGranularity) -> [Int32] {
        switch granularity {
        case .character: return characterOffsets()
        case .word: return wordOffsets(splittingAtNewline: false)
        case .line: return lineOffsets()
        }
    }

    func lineOffsets() -> [Int32] {
        var result: [Int32] = [0]
        for (index, byte) in bytes.enumerated() where byte == 0x0A {
            result.append(Int32(index + 1))
        }
        if Int(result[result.count - 1]) != bytes.count { result.append(Int32(bytes.count)) }
        return result
    }

    func characterOffsets() -> [Int32] {
        let count = bytes.count
        var result: [Int32] = [0]
        result.reserveCapacity(count + 1)
        var position = 0
        while position < count {
            position = characterEnd(from: position)
            result.append(Int32(position))
        }
        return result
    }

    /// 单词边界；`splittingAtNewline` 为真时空白串在每个换行符后断开，使行边界必为单词边界。
    func wordOffsets(splittingAtNewline: Bool) -> [Int32] {
        enum Kind { case word, space, other }
        let count = bytes.count
        var result: [Int32] = [0]
        var previous = Kind.other
        var position = 0
        while position < count {
            let end = characterEnd(from: position)
            let kind: Kind
            if end - position == 1 {
                switch bytes[position] {
                case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x5F: kind = .word
                case 0x09...0x0D, 0x20: kind = .space
                default: kind = .other
                }
            } else {
                let character = text[index(at: position)]
                if Self.isCJK(character) {
                    kind = .other
                } else if character.isLetter || character.isNumber {
                    kind = .word
                } else if character.isWhitespace {
                    kind = .space
                } else {
                    kind = .other
                }
            }
            let continues = position > 0 && kind == previous && kind != .other
                && !(splittingAtNewline && bytes[position - 1] == 0x0A)
            if continues {
                result[result.count - 1] = Int32(end)
            } else {
                result.append(Int32(end))
            }
            previous = kind
            position = end
        }
        return result
    }

    func string(_ range: Range<Int>) -> String {
        String(decoding: bytes[range], as: UTF8.self)
    }

    private func index(at position: Int) -> String.Index {
        text.utf8.index(text.utf8.startIndex, offsetBy: position)
    }

    /// `position` 处字符（扩展字素簇）的结束偏移。相邻两个 ASCII 之间除 CRLF 外必为边界，无需查 Unicode 表。
    private func characterEnd(from position: Int) -> Int {
        let next = position + 1
        if bytes[position] < 0x80 {
            if next == bytes.count { return next }
            if bytes[next] < 0x80 {
                return bytes[position] == 0x0D && bytes[next] == 0x0A ? next + 1 : next
            }
        }
        return text.utf8.distance(from: text.utf8.startIndex, to: text.index(after: index(at: position)))
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return false }
        switch scalar.value {
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F:
            return true
        default:
            return false
        }
    }
}

/// 两段文本之间一段连续相同的 token。
struct TextDiffMatch: Equatable {
    var old: Int
    var new: Int
    var count: Int
}

/// 求两段文本的 token 对齐。
///
/// 编辑距离不超过 `maxEditDistance` 时用 Myers 算法得到最短编辑脚本。超过时先按行对齐，
/// 再只在有改动的行块内部按单词、字符细化；每一层都有固定的步数预算，因此耗时与内存有上界，
/// 代价是结果不保证最短。毫不相干的大段文本不拼凑零星相同的字词，仍显示为整段替换。
enum TextDiffAligner {
    /// 保证得到最短编辑脚本的编辑距离上限。
    static let maxEditDistance = 800
    /// 每一层对齐的步数预算，用完后尚未对齐的部分按整段替换处理。
    private static let stepBudget = 1 << 27

    /// 返回按位置递增、互不相邻的相同片段（下标为 `granularity` 粒度的 token 序号）。
    static func align(
        _ old: TextDiffSource, _ oldOffsets: [Int32],
        _ new: TextDiffSource, _ newOffsets: [Int32],
        granularity: TextDiffGranularity
    ) -> [TextDiffMatch] {
        let whole = Block(old: 0..<(oldOffsets.count - 1), new: 0..<(newOffsets.count - 1))
        var finest = Level(old, oldOffsets, new, newOffsets, blocks: [whole])
        if let exact = finest.shortest(whole) { return exact }

        var coarser: [([Int32], [Int32])] = []
        switch granularity {
        case .line:
            break
        case .word:
            coarser = [(unitsEndingWithNewline(old, oldOffsets), unitsEndingWithNewline(new, newOffsets))]
        case .character:
            coarser = [
                (old.lineOffsets(), new.lineOffsets()),
                (old.wordOffsets(splittingAtNewline: true), new.wordOffsets(splittingAtNewline: true)),
            ]
        }

        var matches: [TextDiffMatch] = []
        var byteBlocks = [Block(old: 0..<old.bytes.count, new: 0..<new.bytes.count)]
        for (depth, (oldCoarse, newCoarse)) in coarser.enumerated() {
            let blocks = byteBlocks.map { $0.tokens(oldCoarse, newCoarse) }
            var level = Level(old, oldCoarse, new, newCoarse, blocks: blocks)
            byteBlocks = []
            for block in blocks {
                let found = level.align(block, fragments: depth == 0 ? .keep : .drop)
                for match in found {
                    let same = Block(
                        old: Int(oldCoarse[match.old])..<Int(oldCoarse[match.old + match.count]),
                        new: Int(newCoarse[match.new])..<Int(newCoarse[match.new + match.count])
                    ).tokens(oldOffsets, newOffsets)
                    matches.append(TextDiffMatch(old: same.old.lowerBound, new: same.new.lowerBound, count: same.old.count))
                }
                for gap in gaps(between: found, in: block) where !gap.old.isEmpty && !gap.new.isEmpty {
                    byteBlocks.append(Block(
                        old: Int(oldCoarse[gap.old.lowerBound])..<Int(oldCoarse[gap.old.upperBound]),
                        new: Int(newCoarse[gap.new.lowerBound])..<Int(newCoarse[gap.new.upperBound])
                    ))
                }
            }
        }
        let blocks = byteBlocks.map { $0.tokens(oldOffsets, newOffsets) }
        finest.resetBudget(for: blocks)
        for block in blocks {
            matches += finest.align(block, fragments: granularity == .line ? .keep : .keepIfShortest)
        }
        return joined(matches.sorted { $0.old < $1.old })
    }

    /// 相同片段之间（含首尾）的改动块，两侧均为空的不返回。
    static func gaps(between matches: [TextDiffMatch], in block: Block) -> [Block] {
        var result: [Block] = []
        var old = block.old.lowerBound
        var new = block.new.lowerBound
        for match in matches + [TextDiffMatch(old: block.old.upperBound, new: block.new.upperBound, count: 0)] {
            if match.old > old || match.new > new {
                result.append(Block(old: old..<match.old, new: new..<match.new))
            }
            old = match.old + match.count
            new = match.new + match.count
        }
        return result
    }

    struct Block: Equatable {
        var old: Range<Int>
        var new: Range<Int>

        /// 把字节范围换算成 token 序号范围；范围端点必须落在 token 边界上。
        fileprivate func tokens(_ oldOffsets: [Int32], _ newOffsets: [Int32]) -> Block {
            func locate(_ range: Range<Int>, _ offsets: [Int32]) -> Range<Int> {
                func position(of byte: Int) -> Int {
                    var low = 0
                    var high = offsets.count - 1
                    while low < high {
                        let middle = (low + high) / 2
                        if Int(offsets[middle]) < byte { low = middle + 1 } else { high = middle }
                    }
                    return low
                }
                return position(of: range.lowerBound)..<position(of: range.upperBound)
            }
            return Block(old: locate(old, oldOffsets), new: locate(new, newOffsets))
        }
    }

    /// 把 token 归并成以换行结尾的单元，单元边界必为 token 边界。
    private static func unitsEndingWithNewline(_ source: TextDiffSource, _ offsets: [Int32]) -> [Int32] {
        var result: [Int32] = [0]
        for index in offsets.indices.dropFirst() {
            let token = Int(offsets[index - 1])..<Int(offsets[index])
            if index == offsets.count - 1 || source.bytes[token].contains(0x0A) {
                result.append(offsets[index])
            }
        }
        return result
    }

    private static func joined(_ matches: [TextDiffMatch]) -> [TextDiffMatch] {
        var result: [TextDiffMatch] = []
        for match in matches where match.count > 0 {
            if let last = result.last, last.old + last.count == match.old, last.new + last.count == match.new {
                result[result.count - 1].count += match.count
            } else {
                result.append(match)
            }
        }
        return result
    }

    // MARK: - 单一粒度上的对齐

    /// 对齐结果只由零星短片段组成时的处理方式。
    private enum FragmentPolicy {
        case keep, keepIfShortest, drop
    }

    private struct Level {
        /// 相同片段平均短于这个字节数时视为零星拼凑。
        private static let minAverageMatchBytes = 4

        private let oldOffsets: [Int32]
        /// 每个 token 的编号，内容相同则编号相同；只为参与对齐的块编号，其余为 -1。
        private let a: [Int32]
        private let b: [Int32]
        private var budget = stepBudget
        private var editLimit = maxEditDistance
        private var frontier = [Int32](repeating: 0, count: 2 * maxEditDistance + 3)
        /// 第 d 步结束时各对角线的 x，共 d + 1 项，依次存放。
        private var trace: [Int32] = []

        init(
            _ old: TextDiffSource, _ oldOffsets: [Int32],
            _ new: TextDiffSource, _ newOffsets: [Int32],
            blocks: [Block]
        ) {
            self.oldOffsets = oldOffsets
            var interner = TokenInterner()
            a = interner.number(old.bytes, oldOffsets, ranges: blocks.map(\.old))
            b = interner.number(new.bytes, newOffsets, ranges: blocks.map(\.new))
            resetBudget(for: blocks)
        }

        /// 规模越大，单次搜索允许的编辑距离越小，使总步数不超过预算。
        mutating func resetBudget(for blocks: [Block]) {
            let total = blocks.reduce(1) { $0 + $1.old.count + $1.new.count }
            budget = stepBudget
            editLimit = min(maxEditDistance, max(64, stepBudget / total))
        }

        /// 最短编辑脚本；编辑距离超过 `maxEditDistance` 时返回 nil。
        mutating func shortest(_ block: Block) -> [TextDiffMatch]? {
            let (head, middle, tail) = trimmed(block)
            guard !middle.old.isEmpty, !middle.new.isEmpty else { return joined(head + tail) }
            let search = advance(a, b, middle, limit: maxEditDistance)
            guard search.finished else { return nil }
            return joined(head + search.matches + tail)
        }

        mutating func align(_ block: Block, fragments: FragmentPolicy) -> [TextDiffMatch] {
            let (head, middle, tail) = trimmed(block)
            guard !middle.old.isEmpty, !middle.new.isEmpty else { return joined(head + tail) }
            let search = advance(a, b, middle, limit: editLimit)
            var matches = search.finished ? search.matches : anchored(middle)
            if fragments == .drop || (fragments == .keepIfShortest && !search.finished), isFragmented(joined(matches)) {
                matches = []
            }
            return joined(head + matches + tail)
        }

        private func isFragmented(_ matches: [TextDiffMatch]) -> Bool {
            let bytes = matches.reduce(0) { $0 + Int(oldOffsets[$1.old + $1.count] - oldOffsets[$1.old]) }
            return bytes < Self.minAverageMatchBytes * matches.count
        }

        private func trimmed(_ block: Block) -> (head: [TextDiffMatch], middle: Block, tail: [TextDiffMatch]) {
            var middle = block
            while let x = middle.old.first, let y = middle.new.first, a[x] == b[y] {
                middle.old.removeFirst()
                middle.new.removeFirst()
            }
            while let x = middle.old.last, let y = middle.new.last, a[x] == b[y] {
                middle.old.removeLast()
                middle.new.removeLast()
            }
            let head = TextDiffMatch(
                old: block.old.lowerBound, new: block.new.lowerBound,
                count: middle.old.lowerBound - block.old.lowerBound
            )
            let tail = TextDiffMatch(
                old: middle.old.upperBound, new: middle.new.upperBound,
                count: block.old.upperBound - middle.old.upperBound
            )
            return ([head], middle, [tail])
        }

        /// 先剔除只在一侧出现的 token，再以两侧都恰好出现一次的 token 作锚点切开，逐段搜索。
        private mutating func anchored(_ block: Block) -> [TextDiffMatch] {
            var occurrences: [Int32: (old: Int32, new: Int32)] = [:]
            for x in block.old { occurrences[a[x], default: (0, 0)].old += 1 }
            for y in block.new { occurrences[b[y], default: (0, 0)].new += 1 }

            let oldKept = block.old.filter { occurrences[a[$0]]!.new > 0 }
            let newKept = block.new.filter { occurrences[b[$0]]!.old > 0 }
            guard !oldKept.isEmpty else { return [] }
            let oldNumbers = oldKept.map { a[$0] }
            let newNumbers = newKept.map { b[$0] }

            var uniqueInNew: [Int32: Int] = [:]
            for (y, number) in newNumbers.enumerated() where occurrences[number]! == (1, 1) {
                uniqueInNew[number] = y
            }
            let candidates = oldNumbers.enumerated().compactMap { x, number in
                uniqueInNew[number].map { (old: x, new: $0) }
            }

            var found: [TextDiffMatch] = []
            var start = (old: 0, new: 0)
            for anchor in longestIncreasing(candidates) + [(old: oldNumbers.count, new: newNumbers.count)] {
                found += searchInSteps(
                    oldNumbers, newNumbers,
                    Block(old: start.old..<anchor.old, new: start.new..<anchor.new)
                )
                if anchor.old < oldNumbers.count {
                    found.append(TextDiffMatch(old: anchor.old, new: anchor.new, count: 1))
                }
                start = (anchor.old + 1, anchor.new + 1)
            }
            return found.flatMap { match in
                (0..<match.count).map {
                    TextDiffMatch(old: oldKept[match.old + $0], new: newKept[match.new + $0], count: 1)
                }
            }
        }

        /// 反复从当前位置搜索到编辑距离上限，提交走得最远的路径后继续，直到走完或预算用尽。
        private mutating func searchInSteps(_ a: [Int32], _ b: [Int32], _ block: Block) -> [TextDiffMatch] {
            var found: [TextDiffMatch] = []
            var rest = block
            while !rest.old.isEmpty, !rest.new.isEmpty, budget > 0 {
                let search = advance(a, b, rest, limit: editLimit)
                found += search.matches
                if search.finished { break }
                rest.old = search.end.old..<rest.old.upperBound
                rest.new = search.end.new..<rest.new.upperBound
            }
            return found
        }

        /// Myers 贪心搜索。编辑距离达到 `limit` 仍未走到终点时，返回走得最远的一条路径。
        private mutating func advance(
            _ a: [Int32], _ b: [Int32], _ block: Block, limit: Int
        ) -> (matches: [TextDiffMatch], end: (old: Int, new: Int), finished: Bool) {
            let n = block.old.count
            let m = block.new.count
            let aStart = block.old.lowerBound
            let bStart = block.new.lowerBound
            let limit = min(limit, n + m)
            let center = maxEditDistance + 1
            for index in (center - limit - 1)...(center + limit + 1) { frontier[index] = 0 }
            var steps = 0
            var reached: (d: Int, x: Int, y: Int)?
            var furthest = (d: 0, x: 0, y: 0)
            let allowance = budget
            var trace = self.trace
            self.trace = []
            trace.removeAll(keepingCapacity: true)
            defer { self.trace = trace }
            a.withUnsafeBufferPointer { a in
                b.withUnsafeBufferPointer { b in
                    frontier.withUnsafeMutableBufferPointer { v in
                        search: for d in 0...limit {
                            var best = (d: d, x: -1, y: 0)
                            for k in stride(from: -d, through: d, by: 2) {
                                let i = k + center
                                var x: Int
                                if d == 0 {
                                    x = 0
                                } else if k == -d || (k != d && v[i - 1] < v[i + 1]) {
                                    x = Int(v[i + 1])
                                } else {
                                    x = Int(v[i - 1]) + 1
                                }
                                var y = x - k
                                let before = x
                                while x < n, y < m, a[aStart + x] == b[bStart + y] {
                                    x += 1
                                    y += 1
                                }
                                steps += x - before
                                v[i] = Int32(x)
                                trace.append(Int32(x))
                                if x >= n && y >= m {
                                    reached = (d, x, y)
                                    break search
                                }
                                if x <= n && y <= m && x + y > best.x + best.y { best = (d, x, y) }
                            }
                            if best.x + best.y > furthest.x + furthest.y { furthest = best }
                            steps += d + 1
                            if steps > allowance { break }
                        }
                    }
                }
            }
            budget -= steps

            let end = reached ?? furthest
            var matches: [TextDiffMatch] = []
            var (d, x, y) = end
            while true {
                var previousX = 0
                var previousY = 0
                var afterEdit = 0
                if d > 0 {
                    // 第 d - 1 步对角线 k' 的 x 位于该步起点之后第 (k' + d - 1) / 2 项。
                    let base = d * (d - 1) / 2
                    func previous(_ k: Int) -> Int { Int(trace[base + (k + d - 1) / 2]) }
                    let k = x - y
                    let down = k == -d || (k != d && previous(k - 1) < previous(k + 1))
                    previousX = previous(down ? k + 1 : k - 1)
                    previousY = previousX - (down ? k + 1 : k - 1)
                    afterEdit = down ? previousX : previousX + 1
                }
                if x > afterEdit {
                    let count = x - afterEdit
                    matches.append(TextDiffMatch(old: aStart + afterEdit, new: bStart + y - count, count: count))
                }
                if d == 0 { break }
                (d, x, y) = (d - 1, previousX, previousY)
            }
            return (matches.reversed(), (aStart + end.x, bStart + end.y), reached != nil)
        }

        /// 旧侧已递增的候选锚点中，新侧也递增的最长子序列。
        private func longestIncreasing(_ candidates: [(old: Int, new: Int)]) -> [(old: Int, new: Int)] {
            var tails: [Int] = []
            var previous = [Int](repeating: -1, count: candidates.count)
            for (index, candidate) in candidates.enumerated() {
                var low = 0
                var high = tails.count
                while low < high {
                    let middle = (low + high) / 2
                    if candidates[tails[middle]].new < candidate.new { low = middle + 1 } else { high = middle }
                }
                if low > 0 { previous[index] = tails[low - 1] }
                if low == tails.count { tails.append(index) } else { tails[low] = index }
            }
            var result: [(old: Int, new: Int)] = []
            var index = tails.last ?? -1
            while index >= 0 {
                result.append(candidates[index])
                index = previous[index]
            }
            return result.reversed()
        }
    }

    /// 给 token 编号：内容逐字节相同则编号相同。单字节 token 直接以字节值为编号。
    private struct TokenInterner {
        private struct Entry {
            let hash: UInt64
            let number: Int32
            let token: ArraySlice<UInt8>
        }
        private var slots = [Int32](repeating: -1, count: 1024)
        private var entries: [Entry] = []

        mutating func number(_ bytes: [UInt8], _ offsets: [Int32], ranges: [Range<Int>]) -> [Int32] {
            var result = [Int32](repeating: -1, count: offsets.count - 1)
            for range in ranges {
                for index in range {
                    let start = Int(offsets[index])
                    let end = Int(offsets[index + 1])
                    result[index] = end - start == 1 ? Int32(bytes[start]) : intern(bytes, start, end)
                }
            }
            return result
        }

        private mutating func intern(_ bytes: [UInt8], _ start: Int, _ end: Int) -> Int32 {
            var hash: UInt64 = 0xCBF2_9CE4_8422_2325
            for index in start..<end { hash = (hash ^ UInt64(bytes[index])) &* 0x100_0000_01B3 }
            hash ^= hash >> 32
            var slot = Int(truncatingIfNeeded: hash) & (slots.count - 1)
            while slots[slot] >= 0 {
                let entry = entries[Int(slots[slot])]
                if entry.hash == hash, entry.token.count == end - start, entry.token.elementsEqual(bytes[start..<end]) {
                    return entry.number
                }
                slot = (slot + 1) & (slots.count - 1)
            }
            let number = Int32(256 + entries.count)
            slots[slot] = Int32(entries.count)
            entries.append(Entry(hash: hash, number: number, token: bytes[start..<end]))
            if entries.count * 2 > slots.count { grow() }
            return number
        }

        private mutating func grow() {
            slots = [Int32](repeating: -1, count: slots.count * 4)
            for (index, entry) in entries.enumerated() {
                var slot = Int(truncatingIfNeeded: entry.hash) & (slots.count - 1)
                while slots[slot] >= 0 { slot = (slot + 1) & (slots.count - 1) }
                slots[slot] = Int32(index)
            }
        }
    }
}
