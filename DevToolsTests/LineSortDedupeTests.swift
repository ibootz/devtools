import XCTest
@testable import DevTools

final class LineSortDedupeTests: XCTestCase {

    func testSortAscendingAndDescending() {
        let input = "banana\napple\ncherry"

        let ascending = LineSortDedupeLogic.process(input)
        XCTAssertEqual(ascending.text, "apple\nbanana\ncherry")
        XCTAssertEqual(ascending.stats, LineSortStats(inputLines: 3, outputLines: 3, duplicatesRemoved: 0, emptyLinesRemoved: 0, trimmedLines: 0))

        let descending = LineSortDedupeLogic.process(input, options: LineSortOptions(ascending: false))
        XCTAssertEqual(descending.text, "cherry\nbanana\napple")
        XCTAssertEqual(descending.stats.outputLines, 3)
    }

    func testCaseSensitiveAndInsensitive() {
        let input = "Banana\napple\nCherry"

        let sensitive = LineSortDedupeLogic.process(input)
        XCTAssertEqual(sensitive.text, "Banana\nCherry\napple")

        let insensitive = LineSortDedupeLogic.process(input, options: LineSortOptions(caseSensitive: false))
        XCTAssertEqual(insensitive.text, "apple\nBanana\nCherry")

        let tieBreak = LineSortDedupeLogic.process("a\nA", options: LineSortOptions(caseSensitive: false))
        XCTAssertEqual(tieBreak.text, "A\na")
    }

    func testDedupe() {
        let input = "apple\nbanana\napple\ncherry\nbanana"
        let deduped = LineSortDedupeLogic.process(input, options: LineSortOptions(dedupe: true))
        XCTAssertEqual(deduped.text, "apple\nbanana\ncherry")
        XCTAssertEqual(deduped.stats.inputLines, 5)
        XCTAssertEqual(deduped.stats.outputLines, 3)
        XCTAssertEqual(deduped.stats.duplicatesRemoved, 2)

        let caseInsensitive = LineSortDedupeLogic.process(
            "Apple\napple\nAPPLE\nbanana",
            options: LineSortOptions(caseSensitive: false, dedupe: true)
        )
        XCTAssertEqual(caseInsensitive.text, "Apple\nbanana")
        XCTAssertEqual(caseInsensitive.stats.duplicatesRemoved, 2)

        let notDeduped = LineSortDedupeLogic.process(input, options: LineSortOptions(dedupe: false))
        XCTAssertEqual(notDeduped.stats.duplicatesRemoved, 0)
        XCTAssertEqual(notDeduped.stats.outputLines, 5)
    }

    func testTrimWhitespace() {
        let input = "  b  \n a \n  b  \n"
        let result = LineSortDedupeLogic.process(
            input,
            options: LineSortOptions(dedupe: true, trimWhitespace: true)
        )
        XCTAssertEqual(result.text, "a\nb")
        XCTAssertEqual(result.stats, LineSortStats(inputLines: 3, outputLines: 2, duplicatesRemoved: 1, emptyLinesRemoved: 0, trimmedLines: 3))

        let untouched = LineSortDedupeLogic.process(" b \n a ", options: LineSortOptions())
        XCTAssertEqual(untouched.text, " a \n b ")
        XCTAssertEqual(untouched.stats.trimmedLines, 0)
    }

    func testRemoveEmptyLines() {
        let input = "b\n\n  \na\n\n"
        let keptSpaces = LineSortDedupeLogic.process(input, options: LineSortOptions(removeEmptyLines: true))
        XCTAssertEqual(keptSpaces.text, "  \na\nb")
        XCTAssertEqual(keptSpaces.stats, LineSortStats(inputLines: 5, outputLines: 3, duplicatesRemoved: 0, emptyLinesRemoved: 2, trimmedLines: 0))

        let withTrim = LineSortDedupeLogic.process(
            input,
            options: LineSortOptions(trimWhitespace: true, removeEmptyLines: true)
        )
        XCTAssertEqual(withTrim.text, "a\nb")
        XCTAssertEqual(withTrim.stats, LineSortStats(inputLines: 5, outputLines: 2, duplicatesRemoved: 0, emptyLinesRemoved: 3, trimmedLines: 1))
    }

    func testReverseAndLineEndings() {
        let crlf = LineSortDedupeLogic.process("c\r\nb\r\na\r\n")
        XCTAssertEqual(crlf.text, "a\nb\nc")
        XCTAssertEqual(crlf.stats.inputLines, 3)

        let cr = LineSortDedupeLogic.process("c\rb\ra")
        XCTAssertEqual(cr.text, "a\nb\nc")

        let reversed = LineSortDedupeLogic.process("c\nb\na", options: LineSortOptions(reverse: true))
        XCTAssertEqual(reversed.text, "c\nb\na")

        let descendingReversed = LineSortDedupeLogic.process(
            "c\nb\na",
            options: LineSortOptions(ascending: false, reverse: true)
        )
        XCTAssertEqual(descendingReversed.text, "a\nb\nc")

        let trailingBlank = LineSortDedupeLogic.process("b\na\n\n")
        XCTAssertEqual(trailingBlank.text, "\na\nb")
        XCTAssertEqual(trailingBlank.stats.inputLines, 3)
        XCTAssertEqual(trailingBlank.stats.outputLines, 3)
    }

    func testEmptyInputAndSplitLines() {
        let empty = LineSortDedupeLogic.process("")
        XCTAssertEqual(empty.text, "")
        XCTAssertEqual(empty.stats, LineSortStats(inputLines: 0, outputLines: 0, duplicatesRemoved: 0, emptyLinesRemoved: 0, trimmedLines: 0))
        XCTAssertEqual(LineSortDedupeLogic.sortedLines(""), [])

        let singleNewline = LineSortDedupeLogic.process("\n")
        XCTAssertEqual(singleNewline.text, "")
        XCTAssertEqual(singleNewline.stats.inputLines, 1)
        XCTAssertEqual(singleNewline.stats.outputLines, 1)

        XCTAssertEqual(LineSortDedupeLogic.splitLines("a\n"), ["a"])
        XCTAssertEqual(LineSortDedupeLogic.splitLines("a\r\nb\rc"), ["a", "b", "c"])
        XCTAssertEqual(LineSortDedupeLogic.splitLines("\n\n"), ["", ""])
        XCTAssertEqual(LineSortDedupeLogic.splitLines(""), [])

        let spacesOnly = LineSortDedupeLogic.process("   ")
        XCTAssertEqual(spacesOnly.text, "   ")
        let trimmedSpaces = LineSortDedupeLogic.process("   ", options: LineSortOptions(trimWhitespace: true))
        XCTAssertEqual(trimmedSpaces.text, "")
        XCTAssertEqual(trimmedSpaces.stats.trimmedLines, 1)
    }

    func testCaseInsensitiveDedupeAndSortedLines() {
        let input = "b\na\nB\nA\nb"
        let result = LineSortDedupeLogic.process(
            input,
            options: LineSortOptions(caseSensitive: false, dedupe: true)
        )
        XCTAssertEqual(result.text, "a\nb")
        XCTAssertEqual(result.stats.inputLines, 5)
        XCTAssertEqual(result.stats.outputLines, 2)
        XCTAssertEqual(result.stats.duplicatesRemoved, 3)

        let lines = LineSortDedupeLogic.sortedLines("b\nA\na", options: LineSortOptions(caseSensitive: false, dedupe: true))
        XCTAssertEqual(lines, ["A", "b"])
    }

    /// 忽略大小写排序的期望值取自 Python `sorted(lines, key=lambda s: (s.lower(), s))`。
    func testCaseInsensitiveOrderMatchesReference() {
        let result = LineSortDedupeLogic.process(
            "b\nA\na\nZ\n_\n\nB\n中\né\n10\n9\na",
            options: LineSortOptions(caseSensitive: false)
        )
        XCTAssertEqual(result.text, "\n10\n9\n_\nA\na\na\nB\nb\nZ\né\n中")
    }
}
