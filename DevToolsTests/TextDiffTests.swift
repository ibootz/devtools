import XCTest
@testable import DevTools

final class TextDiffTests: XCTestCase {
    private let marker = "\\ No newline at end of file\n"

    func testIdenticalTexts() {
        let result = TextDiffLogic.diff(old: "hello", new: "hello", granularity: .character)
        XCTAssertEqual(result.segments, [DiffSegment(operation: .equal, text: "hello")])
        XCTAssertEqual(result.addedCount, 0)
        XCTAssertEqual(result.removedCount, 0)
        XCTAssertTrue(result.isIdentical)
        XCTAssertEqual(result.unifiedDiff, "")

        let empty = TextDiffLogic.diff(old: "", new: "", granularity: .line)
        XCTAssertTrue(empty.segments.isEmpty)
        XCTAssertEqual(empty.addedCount, 0)
        XCTAssertEqual(empty.removedCount, 0)
        XCTAssertTrue(empty.isIdentical)
        XCTAssertEqual(empty.unifiedDiff, "")
    }

    func testCharacterDiff() {
        let result = TextDiffLogic.diff(old: "ab", new: "ac", granularity: .character)
        XCTAssertEqual(result.segments, [
            DiffSegment(operation: .equal, text: "a"),
            DiffSegment(operation: .delete, text: "b"),
            DiffSegment(operation: .insert, text: "c"),
        ])
        XCTAssertEqual(result.removedCount, 1)
        XCTAssertEqual(result.addedCount, 1)
        XCTAssertFalse(result.isIdentical)
        XCTAssertEqual(result.unifiedDiff, "--- Original\n+++ Modified\n@@ -1,1 +1,1 @@\n-ab\n\(marker)+ac\n\(marker)")
    }

    func testWordDiff() {
        let inserted = TextDiffLogic.diff(old: "hello world", new: "hello swift world", granularity: .word)
        XCTAssertEqual(inserted.segments, [
            DiffSegment(operation: .equal, text: "hello "),
            DiffSegment(operation: .insert, text: "swift "),
            DiffSegment(operation: .equal, text: "world"),
        ])
        XCTAssertEqual(inserted.addedCount, 2) // "swift" 与紧随其后的空格两个 token
        XCTAssertEqual(inserted.removedCount, 0)

        let replaced = TextDiffLogic.diff(old: "foo bar", new: "foo baz", granularity: .word)
        XCTAssertEqual(replaced.segments, [
            DiffSegment(operation: .equal, text: "foo "),
            DiffSegment(operation: .delete, text: "bar"),
            DiffSegment(operation: .insert, text: "baz"),
        ])

        let cjk = TextDiffLogic.diff(old: "中文测试", new: "中文改动", granularity: .word)
        XCTAssertEqual(cjk.segments, [
            DiffSegment(operation: .equal, text: "中文"),
            DiffSegment(operation: .delete, text: "测试"),
            DiffSegment(operation: .insert, text: "改动"),
        ])
    }

    func testLineDiffAndUnifiedOutput() {
        let result = TextDiffLogic.diff(old: "a\nb\nc", new: "a\nx\nc", granularity: .line)
        XCTAssertEqual(result.segments, [
            DiffSegment(operation: .equal, text: "a\n"),
            DiffSegment(operation: .delete, text: "b\n"),
            DiffSegment(operation: .insert, text: "x\n"),
            DiffSegment(operation: .equal, text: "c"),
        ])
        XCTAssertEqual(result.removedCount, 1)
        XCTAssertEqual(result.addedCount, 1)
        XCTAssertEqual(
            result.unifiedDiff,
            "--- Original\n+++ Modified\n@@ -1,3 +1,3 @@\n a\n-b\n+x\n c\n\(marker)"
        )
    }

    func testUnifiedDiffContextGrouping() {
        let old = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10"
        let new = "1\nX\n3\n4\n5\n6\n7\n8\nY\n10"

        let context1 = "--- Original\n+++ Modified\n"
            + "@@ -1,3 +1,3 @@\n 1\n-2\n+X\n 3\n"
            + "@@ -8,3 +8,3 @@\n 8\n-9\n+Y\n 10\n\(marker)"
        XCTAssertEqual(TextDiffLogic.unifiedDiff(old: old, new: new, context: 1), context1)

        let context3 = "--- Original\n+++ Modified\n"
            + "@@ -1,10 +1,10 @@\n 1\n-2\n+X\n 3\n 4\n 5\n 6\n 7\n 8\n-9\n+Y\n 10\n\(marker)"
        XCTAssertEqual(TextDiffLogic.unifiedDiff(old: old, new: new, context: 3), context3)

        XCTAssertEqual(TextDiffLogic.unifiedDiff(old: "same\nlines", new: "same\nlines"), "")
    }

    func testEmptyInputsAndInsertionAtStart() {
        let insert = TextDiffLogic.diff(old: "", new: "abc", granularity: .character)
        XCTAssertEqual(insert.segments, [DiffSegment(operation: .insert, text: "abc")])
        XCTAssertEqual(insert.addedCount, 3)
        XCTAssertEqual(insert.removedCount, 0)
        XCTAssertFalse(insert.isIdentical)
        XCTAssertEqual(
            insert.unifiedDiff,
            "--- Original\n+++ Modified\n@@ -0,0 +1,1 @@\n+abc\n\(marker)"
        )

        let delete = TextDiffLogic.diff(old: "abc", new: "", granularity: .character)
        XCTAssertEqual(delete.segments, [DiffSegment(operation: .delete, text: "abc")])
        XCTAssertEqual(delete.addedCount, 0)
        XCTAssertEqual(delete.removedCount, 3)
        XCTAssertEqual(
            delete.unifiedDiff,
            "--- Original\n+++ Modified\n@@ -1,1 +0,0 @@\n-abc\n\(marker)"
        )
    }

    func testCustomLabelsAndReconstructionConservation() {
        XCTAssertEqual(
            TextDiffLogic.unifiedDiff(old: "a", new: "b", oldLabel: "old.txt", newLabel: "new.txt"),
            "--- old.txt\n+++ new.txt\n@@ -1,1 +1,1 @@\n-a\n\(marker)+b\n\(marker)"
        )

        let pairs: [(String, String)] = [
            ("line1\nline2\nline3\n", "line1\nlineX\nline3\n"),
            ("a\n\nb\n", "a\nb\n"),
            ("中文测试\n第二行", "中文测试\n第二行\n第三行"),
            ("foo\r\nbar", "foo\nbar"),
            ("", "abc\ndef\n"),
            ("abc def", "abc def"),
        ]
        for (old, new) in pairs {
            for granularity in TextDiffGranularity.allCases {
                let result = TextDiffLogic.diff(old: old, new: new, granularity: granularity)
                let oldReconstructed = result.segments
                    .filter { $0.operation != .insert }
                    .map(\.text)
                    .joined()
                let newReconstructed = result.segments
                    .filter { $0.operation != .delete }
                    .map(\.text)
                    .joined()
                XCTAssertEqual(oldReconstructed, old, "旧文本重建不一致，粒度：\(granularity.rawValue)")
                XCTAssertEqual(newReconstructed, new, "新文本重建不一致，粒度：\(granularity.rawValue)")
                for (first, second) in zip(result.segments, result.segments.dropFirst()) {
                    XCTAssertNotEqual(first.operation, second.operation, "相邻片段操作类型不应重复")
                }
            }
        }
    }

    func testPerformanceFallback() {
        let old = String(repeating: "a\n", count: 1600)
        let new = String(repeating: "b\n", count: 1600)
        let result = TextDiffLogic.diff(old: old, new: new, granularity: .line)
        XCTAssertEqual(result.segments.count, 2)
        XCTAssertEqual(result.segments[0].operation, .delete)
        XCTAssertEqual(result.segments[1].operation, .insert)
        XCTAssertEqual(result.removedCount, 1600)
        XCTAssertEqual(result.addedCount, 1600)
        XCTAssertEqual(result.segments[0].text.count, 3200)
        XCTAssertEqual(result.segments[1].text.count, 3200)
    }

    func testTokenization() {
        XCTAssertEqual(TextDiffLogic.lineTokens("a\nb"), ["a\n", "b"])
        XCTAssertEqual(TextDiffLogic.lineTokens("a\n"), ["a\n"])
        XCTAssertEqual(TextDiffLogic.lineTokens(""), [])
        XCTAssertEqual(TextDiffLogic.wordTokens("foo, bar!"), ["foo", ",", " ", "bar", "!"])
        XCTAssertEqual(TextDiffLogic.wordTokens("中文 a1"), ["中", "文", " ", "a1"])
        XCTAssertEqual(TextDiffLogic.splitLines("a\nb\n"), ["a", "b"])
        XCTAssertEqual(TextDiffLogic.splitLines("a\n\n"), ["a", ""])
        XCTAssertEqual(TextDiffLogic.splitLines(""), [])
    }

    // MARK: - 对照 git diff --no-index / patch 的结果

    func testCRLFLinesAreComparedSeparately() {
        let result = TextDiffLogic.diff(old: "a\r\nb\r\nc\r\n", new: "a\r\nX\r\nc\r\n", granularity: .line)
        XCTAssertEqual(result.segments, [
            DiffSegment(operation: .equal, text: "a\r\n"),
            DiffSegment(operation: .delete, text: "b\r\n"),
            DiffSegment(operation: .insert, text: "X\r\n"),
            DiffSegment(operation: .equal, text: "c\r\n"),
        ])
        XCTAssertEqual(result.removedCount, 1)
        XCTAssertEqual(result.addedCount, 1)

        let converted = TextDiffLogic.diff(old: "a\r\nb\r\n", new: "a\nb\n", granularity: .line)
        XCTAssertEqual(converted.removedCount, 2)
        XCTAssertEqual(converted.addedCount, 2)
    }

    func testCanonicallyEquivalentTextsAreNotIdentical() {
        let composed = "caf\u{E9}\n"
        let decomposed = "cafe\u{301}\n"
        for granularity in TextDiffGranularity.allCases {
            let result = TextDiffLogic.diff(old: composed, new: decomposed, granularity: granularity)
            XCTAssertFalse(result.isIdentical, granularity.rawValue)
            XCTAssertEqual(result.removedCount, 1)
            XCTAssertEqual(result.addedCount, 1)
            XCTAssertEqual(
                Array(result.unifiedDiff.utf8),
                Array("--- Original\n+++ Modified\n@@ -1,1 +1,1 @@\n-\(composed)+\(decomposed)".utf8)
            )
        }
    }

    func testMissingNewlineOnOneSideIsReported() {
        XCTAssertEqual(
            TextDiffLogic.unifiedDiff(old: "a\nb", new: "a\nb\n"),
            "--- Original\n+++ Modified\n@@ -1,2 +1,2 @@\n a\n-b\n\(marker)+b\n"
        )
        XCTAssertEqual(
            TextDiffLogic.unifiedDiff(old: "a\nb\n", new: "a\nb"),
            "--- Original\n+++ Modified\n@@ -1,2 +1,2 @@\n a\n-b\n+b\n\(marker)"
        )
        XCTAssertEqual(
            TextDiffLogic.unifiedDiff(old: "a\nb", new: "a\nb\nc\n"),
            "--- Original\n+++ Modified\n@@ -1,2 +1,3 @@\n a\n-b\n\(marker)+b\n+c\n"
        )
    }

    /// 编辑量超过最短脚本上限时仍要定位到具体的行与字符，而不是整段替换。
    func testManyScatteredEditsStayLocalized() {
        let old = (0..<10_000).map { "row \($0)\n" }
        let new = old.enumerated().map { $0 % 10 == 5 ? "changed \($0)\n" : $1 }

        let lines = TextDiffLogic.diff(old: old.joined(), new: new.joined(), granularity: .line)
        XCTAssertEqual(lines.removedCount, 1000)
        XCTAssertEqual(lines.addedCount, 1000)
        XCTAssertEqual(lines.segments.count, 3001)

        for granularity in TextDiffGranularity.allCases {
            let result = TextDiffLogic.diff(old: old.joined(), new: new.joined(), granularity: granularity)
            XCTAssertEqual(result.segments.filter { $0.operation != .insert }.map(\.text).joined(), old.joined())
            XCTAssertEqual(result.segments.filter { $0.operation != .delete }.map(\.text).joined(), new.joined())
            let changed = result.segments.filter { $0.operation == .delete }.reduce(0) { $0 + $1.text.utf8.count }
            XCTAssertLessThan(changed, 10_000, granularity.rawValue)
        }
    }

    /// 毫不相干的大段文本整段替换，不拼凑零星相同的字符。
    func testUnrelatedLargeTextsAreReplacedAsAWhole() {
        var rng = LoremIpsumRNG(seed: 1)
        func random() -> String {
            String((0..<3000).map { _ in "abcdefgh".randomElement(using: &rng)! })
        }
        let result = TextDiffLogic.diff(old: random(), new: random(), granularity: .character)
        XCTAssertLessThanOrEqual(result.segments.count, 4)
    }
}
