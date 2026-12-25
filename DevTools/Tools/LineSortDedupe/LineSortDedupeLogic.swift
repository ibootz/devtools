import Foundation

struct LineSortOptions: Equatable {
    var ascending: Bool
    var caseSensitive: Bool
    var dedupe: Bool
    var trimWhitespace: Bool
    var removeEmptyLines: Bool
    var reverse: Bool

    init(
        ascending: Bool = true,
        caseSensitive: Bool = true,
        dedupe: Bool = false,
        trimWhitespace: Bool = false,
        removeEmptyLines: Bool = false,
        reverse: Bool = false
    ) {
        self.ascending = ascending
        self.caseSensitive = caseSensitive
        self.dedupe = dedupe
        self.trimWhitespace = trimWhitespace
        self.removeEmptyLines = removeEmptyLines
        self.reverse = reverse
    }
}

struct LineSortStats: Equatable {
    var inputLines: Int
    var outputLines: Int
    var duplicatesRemoved: Int
    var emptyLinesRemoved: Int
    var trimmedLines: Int
}

struct LineSortResult: Equatable {
    var text: String
    var stats: LineSortStats
}

enum LineSortDedupeLogic {

    static func process(_ input: String, options: LineSortOptions = LineSortOptions()) -> LineSortResult {
        let computed = computeLines(input, options: options)
        return LineSortResult(text: computed.lines.joined(separator: "\n"), stats: computed.stats)
    }

    static func sortedLines(_ input: String, options: LineSortOptions = LineSortOptions()) -> [String] {
        computeLines(input, options: options).lines
    }

    private static func computeLines(_ input: String, options: LineSortOptions) -> (lines: [String], stats: LineSortStats) {
        let rawLines = splitLines(input)
        var trimmedLines = 0
        var emptyLinesRemoved = 0
        var lines: [String] = []
        lines.reserveCapacity(rawLines.count)

        for raw in rawLines {
            var line = raw
            if options.trimWhitespace {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed != line {
                    trimmedLines += 1
                    line = trimmed
                }
            }
            if options.removeEmptyLines && line.isEmpty {
                emptyLinesRemoved += 1
                continue
            }
            lines.append(line)
        }

        var duplicatesRemoved = 0
        if options.dedupe {
            var seen = Set<String>()
            var unique: [String] = []
            unique.reserveCapacity(lines.count)
            for line in lines {
                let key = options.caseSensitive ? line : line.lowercased()
                if seen.insert(key).inserted {
                    unique.append(line)
                } else {
                    duplicatesRemoved += 1
                }
            }
            lines = unique
        }

        lines.sort { lhs, rhs in
            var comparison: ComparisonResult
            if options.caseSensitive {
                comparison = compareStrings(lhs, rhs)
            } else {
                let lowerLHS = lhs.lowercased()
                let lowerRHS = rhs.lowercased()
                comparison = compareStrings(lowerLHS, lowerRHS)
                if comparison == .orderedSame {
                    comparison = compareStrings(lhs, rhs)
                }
            }
            return comparison == .orderedAscending
        }
        if !options.ascending {
            lines.reverse()
        }
        if options.reverse {
            lines.reverse()
        }

        let stats = LineSortStats(
            inputLines: rawLines.count,
            outputLines: lines.count,
            duplicatesRemoved: duplicatesRemoved,
            emptyLinesRemoved: emptyLinesRemoved,
            trimmedLines: trimmedLines
        )
        return (lines, stats)
    }

    /// 按 \n / \r\n / \r 拆行，忽略结尾的单个换行符。
    static func splitLines(_ input: String) -> [String] {
        guard !input.isEmpty else { return [] }
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var text = normalized
        if text.hasSuffix("\n") {
            text.removeLast()
        }
        return text.components(separatedBy: "\n")
    }

    private static func compareStrings(_ lhs: String, _ rhs: String) -> ComparisonResult {
        if lhs == rhs { return .orderedSame }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }
}
