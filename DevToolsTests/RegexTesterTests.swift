import XCTest
@testable import DevTools

final class RegexTesterTests: XCTestCase {

    func testBasicMatches() throws {
        let result = try RegexTesterLogic.test(pattern: "\\d+", text: "a12b345c", replacementTemplate: "<$0>")
        XCTAssertEqual(result.matchCount, 2)
        XCTAssertTrue(result.isMatch)
        XCTAssertEqual(result.matches[0].index, 0)
        XCTAssertEqual(result.matches[0].text, "12")
        XCTAssertEqual(result.matches[0].range, NSRange(location: 1, length: 2))
        XCTAssertEqual(result.matches[1].index, 1)
        XCTAssertEqual(result.matches[1].text, "345")
        XCTAssertEqual(result.matches[1].range, NSRange(location: 4, length: 3))
        XCTAssertTrue(result.matches[0].groups.isEmpty)
        XCTAssertEqual(result.replaced, "a<12>b<345>c")
    }

    func testCaptureGroups() throws {
        let matches = try RegexTesterLogic.matches(pattern: "(\\w+)@([\\w.]+)", text: "foo@bar.com baz@qux.org")
        XCTAssertEqual(matches.count, 2)
        XCTAssertEqual(matches[0].text, "foo@bar.com")
        XCTAssertEqual(matches[0].range, NSRange(location: 0, length: 11))
        XCTAssertEqual(matches[0].groups.count, 2)
        XCTAssertEqual(matches[0].groups[0].index, 1)
        XCTAssertEqual(matches[0].groups[0].text, "foo")
        XCTAssertEqual(matches[0].groups[0].range, NSRange(location: 0, length: 3))
        XCTAssertEqual(matches[0].groups[1].index, 2)
        XCTAssertEqual(matches[0].groups[1].text, "bar.com")
        XCTAssertEqual(matches[0].groups[1].range, NSRange(location: 4, length: 7))
        XCTAssertEqual(matches[1].groups.compactMap(\.text), ["baz", "qux.org"])
        XCTAssertEqual(matches[1].groups[0].range, NSRange(location: 12, length: 3))
        XCTAssertEqual(matches[1].groups[1].range, NSRange(location: 16, length: 7))

        // 未参与匹配的可选捕获组为 nil
        let optional = try RegexTesterLogic.matches(pattern: "(a)|(b)", text: "ab")
        XCTAssertEqual(optional.count, 2)
        XCTAssertEqual(optional[0].text, "a")
        XCTAssertEqual(optional[0].groups[0].text, "a")
        XCTAssertTrue(optional[0].groups[0].isMatched)
        XCTAssertNil(optional[0].groups[1].text)
        XCTAssertNil(optional[0].groups[1].range)
        XCTAssertFalse(optional[0].groups[1].isMatched)
        XCTAssertNil(optional[1].groups[0].text)
        XCTAssertEqual(optional[1].groups[1].text, "b")
        XCTAssertEqual(optional[0].matchedGroups.count, 1)
        XCTAssertEqual(optional[1].matchedGroups.count, 1)
    }

    func testOptionFlags() throws {
        XCTAssertEqual(try RegexTesterLogic.matches(pattern: "foo", text: "Foo foo FOO").count, 1)

        var options = RegexTesterOptions()
        options.ignoreCase = true
        XCTAssertEqual(
            try RegexTesterLogic.matches(pattern: "foo", text: "Foo foo FOO", options: options).map(\.text),
            ["Foo", "foo", "FOO"]
        )

        options = RegexTesterOptions()
        options.multiline = true
        XCTAssertEqual(try RegexTesterLogic.matches(pattern: "^foo$", text: "foo\nbar\nfoo", options: options).count, 2)
        XCTAssertEqual(try RegexTesterLogic.matches(pattern: "^foo$", text: "foo\nbar\nfoo").count, 0)

        options = RegexTesterOptions()
        options.dotMatchesLineSeparators = true
        XCTAssertEqual(
            try RegexTesterLogic.matches(pattern: "a.b", text: "a\nb", options: options).map(\.text),
            ["a\nb"]
        )
        XCTAssertEqual(try RegexTesterLogic.matches(pattern: "a.b", text: "a\nb").count, 0)

        options = RegexTesterOptions()
        options.allowCommentsAndWhitespace = true
        XCTAssertEqual(
            try RegexTesterLogic.matches(pattern: "\\d+   # 数字", text: "abc123", options: options).map(\.text),
            ["123"]
        )
        XCTAssertEqual(try RegexTesterLogic.matches(pattern: "\\d+   # 数字", text: "abc123").count, 0)
    }

    func testReplacementTemplate() throws {
        let swapped = try RegexTesterLogic.replace(pattern: "(\\w+) (\\w+)", text: "John Smith", template: "$2 $1")
        XCTAssertEqual(swapped, "Smith John")

        let result = try RegexTesterLogic.test(
            pattern: "(\\w+)@(\\w+)",
            text: "a@b c@d",
            replacementTemplate: "$2:$1"
        )
        XCTAssertEqual(result.matchCount, 2)
        XCTAssertEqual(result.replaced, "b:a d:c")

        let whole = try RegexTesterLogic.replace(pattern: "\\d+", text: "a12b345", template: "[$0]")
        XCTAssertEqual(whole, "a[12]b[345]")

        let emptyTemplate = try RegexTesterLogic.replace(pattern: "\\d+", text: "a12b345", template: "")
        XCTAssertEqual(emptyTemplate, "ab")
    }

    func testInvalidPatternThrows() {
        XCTAssertThrowsError(try RegexTesterLogic.compile(pattern: "(")) { error in
            guard case RegexTesterError.invalidPattern(let message) = error else {
                return XCTFail("错误类型应为 RegexTesterError.invalidPattern，实际：\(error)")
            }
            XCTAssertFalse(message.isEmpty)
            XCTAssertTrue(error.localizedDescription.contains("无效的正则表达式"))
        }
        XCTAssertThrowsError(try RegexTesterLogic.test(pattern: "[a-", text: "abc"))
        XCTAssertThrowsError(try RegexTesterLogic.compile(pattern: ""))
        XCTAssertThrowsError(try RegexTesterLogic.replace(pattern: "*", text: "abc", template: "x"))
    }

    func testReportListsMatchesAndGroups() throws {
        let matches = try RegexTesterLogic.matches(pattern: "(a)|(b)", text: "a-b")
        XCTAssertEqual(RegexTesterLogic.report(for: matches), """
        #1  位置 0 长度 1  "a"
            捕获组 1: "a"  位置 0 长度 1
            捕获组 2: 未匹配
        #2  位置 2 长度 1  "b"
            捕获组 1: 未匹配
            捕获组 2: "b"  位置 2 长度 1
        """)
        XCTAssertEqual(RegexTesterLogic.report(for: []), "")
    }

    func testReportEscapesControlCharacters() throws {
        let matches = try RegexTesterLogic.matches(pattern: "(?s).+", text: "\\\n\r\t")
        XCTAssertEqual(RegexTesterLogic.report(for: matches), #"#1  位置 0 长度 4  "\\\n\r\t""#)
    }

    func testReportTruncation() throws {
        XCTAssertEqual(RegexTesterLogic.maxReportedMatches, 200)

        let atLimit = try RegexTesterLogic.matches(pattern: "a", text: String(repeating: "a", count: 200))
        let full = RegexTesterLogic.report(for: atLimit).components(separatedBy: "\n")
        XCTAssertEqual(full.count, 200)
        XCTAssertEqual(full.last, "#200  位置 199 长度 1  \"a\"")

        let overLimit = try RegexTesterLogic.matches(pattern: "a", text: String(repeating: "a", count: 201))
        let truncated = RegexTesterLogic.report(for: overLimit).components(separatedBy: "\n")
        XCTAssertEqual(truncated.count, 201)
        XCTAssertEqual(truncated.last, "…… 共 201 个匹配，仅显示前 200 个")
    }

    func testNoMatchAndEmptyText() throws {
        let empty = try RegexTesterLogic.test(pattern: "\\d+", text: "", replacementTemplate: "X")
        XCTAssertTrue(empty.matches.isEmpty)
        XCTAssertFalse(empty.isMatch)
        XCTAssertEqual(empty.matchCount, 0)
        XCTAssertEqual(empty.replaced, "")

        let noMatch = try RegexTesterLogic.test(pattern: "\\d+", text: "abc", replacementTemplate: "X")
        XCTAssertEqual(noMatch.matchCount, 0)
        XCTAssertEqual(noMatch.replaced, "abc")

        let emptyReplacement = try RegexTesterLogic.test(pattern: "\\d+", text: "", replacementTemplate: "")
        XCTAssertEqual(emptyReplacement.replaced, "")
    }

    func testUnicodeRangesAndSubstringHelper() throws {
        let han = try RegexTesterLogic.matches(pattern: "[\\p{Han}]+", text: "a中文b")
        XCTAssertEqual(han.count, 1)
        XCTAssertEqual(han[0].text, "中文")
        XCTAssertEqual(han[0].range, NSRange(location: 1, length: 2))

        let emoji = try RegexTesterLogic.matches(pattern: "😀", text: "a😀b")
        XCTAssertEqual(emoji.count, 1)
        XCTAssertEqual(emoji[0].text, "😀")
        XCTAssertEqual(emoji[0].range, NSRange(location: 1, length: 2))

        XCTAssertEqual(RegexTesterLogic.substring(in: "a😀b", range: NSRange(location: 1, length: 2)), "😀")
        XCTAssertEqual(RegexTesterLogic.substring(in: "abc", range: NSRange(location: 0, length: 3)), "abc")
        XCTAssertNil(RegexTesterLogic.substring(in: "abc", range: NSRange(location: 10, length: 1)))
        XCTAssertNil(RegexTesterLogic.substring(in: "abc", range: NSRange(location: NSNotFound, length: 0)))
    }

    // MARK: - 匹配中止

    func testCatastrophicBacktrackingTimesOut() {
        let text = String(repeating: "a", count: 40) + "b"
        let started = Date()
        XCTAssertThrowsError(try RegexTesterLogic.test(pattern: "(a+)+$", text: text, timeLimit: 0.2)) { error in
            XCTAssertEqual(error as? RegexTesterError, .timedOut(seconds: 0.2))
            XCTAssertTrue(error.localizedDescription.contains("0.2 秒"))
        }
        XCTAssertThrowsError(try RegexTesterLogic.matches(pattern: "(a+)+$", text: text, timeLimit: 0.2))
        XCTAssertThrowsError(try RegexTesterLogic.replace(pattern: "(a+)+$", text: text, template: "", timeLimit: 0.2))
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    /// `(a|b)+` 必然匹配全文；引擎回溯栈溢出时应报错，而不是显示「没有匹配」。
    func testEngineOverflowIsReportedInsteadOfNoMatch() throws {
        XCTAssertEqual(try RegexTesterLogic.matches(pattern: "(a|b)+", text: String(repeating: "ab", count: 500)).count, 1)
        XCTAssertThrowsError(
            try RegexTesterLogic.test(pattern: "(a|b)+", text: String(repeating: "ab", count: 500_000))
        ) { error in
            XCTAssertEqual(error as? RegexTesterError, .matchingFailed)
        }
    }

    /// 期望值取自 NSRegularExpression.stringByReplacingMatches。
    func testReplacementTemplateFollowsFoundationSyntax() throws {
        let templates = ["$0", "[$1]", "$2", "$10", "\\$1", "\\\\$1", "$$1", "$", "$x", "\\n", "中$0😀", ""]
        for pattern in ["(a)", "(a)|(b)", "a*", "(?=b)", "😀", "\r"] {
            let regex = try NSRegularExpression(pattern: pattern)
            for text in ["", "xay", "ab 中文😀ba", "a\r\nb", "😀😀"] {
                for template in templates {
                    let expected = regex.stringByReplacingMatches(
                        in: text, range: NSRange(location: 0, length: text.utf16.count), withTemplate: template
                    )
                    XCTAssertEqual(
                        try RegexTesterLogic.replace(pattern: pattern, text: text, template: template),
                        expected, "\(pattern) | \(text) | \(template)"
                    )
                }
            }
        }
    }

    func testSubstringRejectsOverflowingRange() {
        XCTAssertNil(RegexTesterLogic.substring(in: "abc", range: NSRange(location: 1, length: Int.max)))
        XCTAssertEqual(RegexTesterLogic.substring(in: "abc", range: NSRange(location: 3, length: 0)), "")
    }
}
