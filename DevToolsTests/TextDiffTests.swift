import XCTest
@testable import DevTools

final class TextDiffTests: XCTestCase {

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
        XCTAssertEqual(result.unifiedDiff, "--- Original\n+++ Modified\n@@ -1,1 +1,1 @@\n-ab\n+ac\n")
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
            "--- Original\n+++ Modified\n@@ -1,3 +1,3 @@\n a\n-b\n+x\n c\n"
        )
    }

    func testUnifiedDiffContextGrouping() {
        let old = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10"
        let new = "1\nX\n3\n4\n5\n6\n7\n8\nY\n10"

        let context1 = "--- Original\n+++ Modified\n"
            + "@@ -1,3 +1,3 @@\n 1\n-2\n+X\n 3\n"
            + "@@ -8,3 +8,3 @@\n 8\n-9\n+Y\n 10\n"
        XCTAssertEqual(TextDiffLogic.unifiedDiff(old: old, new: new, context: 1), context1)

        let context3 = "--- Original\n+++ Modified\n"
            + "@@ -1,10 +1,10 @@\n 1\n-2\n+X\n 3\n 4\n 5\n 6\n 7\n 8\n-9\n+Y\n 10\n"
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
            "--- Original\n+++ Modified\n@@ -0,0 +1,1 @@\n+abc\n"
        )

        let delete = TextDiffLogic.diff(old: "abc", new: "", granularity: .character)
        XCTAssertEqual(delete.segments, [DiffSegment(operation: .delete, text: "abc")])
        XCTAssertEqual(delete.addedCount, 0)
        XCTAssertEqual(delete.removedCount, 3)
        XCTAssertEqual(
            delete.unifiedDiff,
            "--- Original\n+++ Modified\n@@ -1,1 +0,0 @@\n-abc\n"
        )
    }

    func testCustomLabelsAndReconstructionConservation() {
        XCTAssertEqual(
            TextDiffLogic.unifiedDiff(old: "a", new: "b", oldLabel: "old.txt", newLabel: "new.txt"),
            "--- old.txt\n+++ new.txt\n@@ -1,1 +1,1 @@\n-a\n+b\n"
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
}
