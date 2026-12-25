import Foundation
import XCTest
@testable import DevTools

final class YAMLToJSONTests: XCTestCase {

    // MARK: - 辅助

    private func lines(_ items: [String]) -> String {
        items.joined(separator: "\n")
    }

    private func assertYAMLParseError(
        _ input: String,
        line expectedLine: Int? = nil,
        column expectedColumn: Int? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try YAMLToJSONLogic.parseYAML(input), file: file, line: line) { error in
            guard let parseError = error as? YAMLToJSONLogic.ParseError else {
                XCTFail("错误类型应为 YAMLToJSONLogic.ParseError，实际为 \(type(of: error))", file: file, line: line)
                return
            }
            if let expectedLine {
                XCTAssertEqual(parseError.line, expectedLine, file: file, line: line)
            }
            if let expectedColumn {
                XCTAssertEqual(parseError.column, expectedColumn, file: file, line: line)
            }
            XCTAssertNotNil(parseError.errorDescription, file: file, line: line)
        }
    }

    // MARK: - 基本转换

    func testConvertSimpleMapping() throws {
        let yaml = lines([
            "name: DevTools",
            "version: 1.2",
            "enabled: true",
            "empty: null"
        ])
        let expected = lines([
            "{",
            "  \"name\": \"DevTools\",",
            "  \"version\": 1.2,",
            "  \"enabled\": true,",
            "  \"empty\": null",
            "}"
        ])
        XCTAssertEqual(try YAMLToJSONLogic.convert(yaml), expected)
    }

    func testConvertNestedMappingsAndSequences() throws {
        let yaml = lines([
            "users:",
            "  - name: Alice",
            "    roles:",
            "      - admin",
            "      - editor",
            "  - name: Bob",
            "    roles: []"
        ])
        let expected = lines([
            "{",
            "  \"users\": [",
            "    {",
            "      \"name\": \"Alice\",",
            "      \"roles\": [",
            "        \"admin\",",
            "        \"editor\"",
            "      ]",
            "    },",
            "    {",
            "      \"name\": \"Bob\",",
            "      \"roles\": []",
            "    }",
            "  ]",
            "}"
        ])
        XCTAssertEqual(try YAMLToJSONLogic.convert(yaml), expected)
    }

    func testSequenceAtSameIndentAsKey() throws {
        let yaml = lines([
            "items:",
            "- one",
            "- two",
            "next: 3"
        ])
        let expected = lines([
            "{",
            "  \"items\": [",
            "    \"one\",",
            "    \"two\"",
            "  ],",
            "  \"next\": 3",
            "}"
        ])
        XCTAssertEqual(try YAMLToJSONLogic.convert(yaml), expected)
    }

    func testInlineNestedSequence() throws {
        let yaml = lines([
            "matrix:",
            "  - - 1",
            "    - 2",
            "  - - 3"
        ])
        let expected: JSONValue = .object([
            .init(
                key: "matrix",
                value: .array([
                    .array([.number("1"), .number("2")]),
                    .array([.number("3")])
                ])
            )
        ])
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML(yaml), expected)
    }

    // MARK: - 引号、注释与流式集合

    func testQuotedStringsAndComments() throws {
        let yaml = lines([
            "# 头部注释",
            "title: \"Hello: # world\" # 行尾注释",
            "single: 'it''s ok'",
            "url: https://example.com/a#frag",
            "quoted: \"line1\\nline2\\t\\u4e2d\\u6587\"",
            "msg: don't # comment"
        ])
        let expected: JSONValue = .object([
            .init(key: "title", value: .string("Hello: # world")),
            .init(key: "single", value: .string("it's ok")),
            .init(key: "url", value: .string("https://example.com/a#frag")),
            .init(key: "quoted", value: .string("line1\nline2\t中文")),
            .init(key: "msg", value: .string("don't"))
        ])
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML(yaml), expected)
    }

    func testDoubleQuotedSurrogatePairEscapes() throws {
        XCTAssertEqual(try YAMLToJSONLogic.convert(#""a\ud83d\ude00b""#), "\"a😀b\"")
        XCTAssertEqual(try YAMLToJSONLogic.convert(#""\U0001F600\u4e2d\x41""#), "\"😀中A\"")

        for invalid in [#""\ud83d""#, #""\ude00""#, #""\ud83dx""#, #""\ud83d\n""#, #""\ud83d\u0041""#, #""\ud83d\ud83d""#, #""\U0000d83d\U0000de00""#] {
            XCTAssertThrowsError(try YAMLToJSONLogic.convert(invalid), invalid) { error in
                XCTAssertEqual(
                    error as? YAMLToJSONLogic.ParseError,
                    YAMLToJSONLogic.ParseError(message: "无效的 Unicode 码点", line: 1, column: 3),
                    invalid
                )
            }
        }
    }

    func testFlowCollections() throws {
        let yaml = "key: {a: 1, b: [true, null, \"x, y\"], c: {d: 2}, e: 'q'}\njsonflow: {\"a\":1, \"b\": 2}\n"
        let expected: JSONValue = .object([
            .init(key: "key", value: .object([
                .init(key: "a", value: .number("1")),
                .init(key: "b", value: .array([.bool(true), .null, .string("x, y")])),
                .init(key: "c", value: .object([.init(key: "d", value: .number("2"))])),
                .init(key: "e", value: .string("q"))
            ])),
            .init(key: "jsonflow", value: .object([
                .init(key: "a", value: .number("1")),
                .init(key: "b", value: .number("2"))
            ]))
        ])
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML(yaml), expected)
    }

    func testQuotedKeysAndBlockScalarInSequence() throws {
        let quotedKeys = "\"a:b\": 1\n'c d': 2\n"
        XCTAssertEqual(
            try YAMLToJSONLogic.parseYAML(quotedKeys),
            .object([
                .init(key: "a:b", value: .number("1")),
                .init(key: "c d", value: .number("2"))
            ])
        )

        let blockInSequence = lines([
            "- |",
            "  first",
            "  second",
            "- plain"
        ])
        XCTAssertEqual(
            try YAMLToJSONLogic.parseYAML(blockInSequence),
            .array([.string("first\nsecond\n"), .string("plain")])
        )
    }

    // MARK: - 块标量

    func testBlockScalars() throws {
        let yaml = lines([
            "literal: |",
            "  line1",
            "  line2",
            "folded: >",
            "  hello",
            "  world",
            "",
            "  next",
            "stripped: |-",
            "  no newline",
            "kept: |+",
            "  keep",
            "",
            "next: 1"
        ])
        let expected: JSONValue = .object([
            .init(key: "literal", value: .string("line1\nline2\n")),
            .init(key: "folded", value: .string("hello world\nnext\n")),
            .init(key: "stripped", value: .string("no newline")),
            .init(key: "kept", value: .string("keep\n\n")),
            .init(key: "next", value: .number("1"))
        ])
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML(yaml), expected)
    }

    // MARK: - 标量类型推断

    func testScalarTypeInference() throws {
        let yaml = lines([
            "a: ~",
            "b: NULL",
            "c: True",
            "d: false",
            "e: +12",
            "f: 0x1F",
            "g: .5",
            "h: 1_000",
            "i: -0x10",
            "j: 2024-01-01",
            "k: yes",
            "l: .inf",
            "m: 007",
            "n: [1, 2, 3]",
            "o: []",
            "p: {}"
        ])
        let expected: JSONValue = .object([
            .init(key: "a", value: .null),
            .init(key: "b", value: .null),
            .init(key: "c", value: .bool(true)),
            .init(key: "d", value: .bool(false)),
            .init(key: "e", value: .number("12")),
            .init(key: "f", value: .number("31")),
            .init(key: "g", value: .number("0.5")),
            .init(key: "h", value: .number("1000")),
            .init(key: "i", value: .number("-16")),
            .init(key: "j", value: .string("2024-01-01")),
            .init(key: "k", value: .string("yes")),
            .init(key: "l", value: .string(".inf")),
            .init(key: "m", value: .number("7")),
            .init(key: "n", value: .array([.number("1"), .number("2"), .number("3")])),
            .init(key: "o", value: .array([])),
            .init(key: "p", value: .object([]))
        ])
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML(yaml), expected)
    }

    // MARK: - 边界输入

    func testEmptyAndCommentsOnlyInputProducesNull() throws {
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML(""), .null)
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML("# only comment\n\n"), .null)
        XCTAssertEqual(try YAMLToJSONLogic.convert(""), "null")
    }

    func testCRLFNormalization() throws {
        let crlf = "name: DevTools\r\nitems:\r\n  - one\r\n  - two\r\n"
        let lf = "name: DevTools\nitems:\n  - one\n  - two\n"
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML(crlf), try YAMLToJSONLogic.parseYAML(lf))
    }

    func testDocumentMarkersAndIndentationOption() throws {
        XCTAssertEqual(
            try YAMLToJSONLogic.convert("---\na: 1\n...\n"),
            lines(["{", "  \"a\": 1", "}"])
        )
        XCTAssertEqual(
            try YAMLToJSONLogic.convert("a: 1", indentation: .fourSpaces),
            lines(["{", "    \"a\": 1", "}"])
        )
        XCTAssertEqual(
            try YAMLToJSONLogic.convert("a: [1, 2]", indentation: .tab),
            lines(["{", "\t\"a\": [", "\t\t1,", "\t\t2", "\t]", "}"])
        )
    }

    // MARK: - 非法输入

    func testInvalidYAMLReportsLineAndColumn() {
        assertYAMLParseError("a: 1\n  b: 2\n", line: 2)
        assertYAMLParseError("key: \"unterminated", line: 1)
        assertYAMLParseError("a:\n\tb: 1\n", line: 2, column: 1)
        assertYAMLParseError("a: |foo\n  x\n")
        assertYAMLParseError("a: 1\n---\nb: 2\n", line: 2)
    }

    // MARK: - 块标量细节（期望值取自 PyYAML）

    private func assertScalar(_ yaml: String, _ expected: String, line: UInt = #line) {
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML(yaml), .object([.init(key: "a", value: .string(expected))]), line: line)
    }

    func testBlockScalarKeepsTabsAndExtraSpaces() {
        assertScalar("a: |\n  all:\n  \tgo build\n", "all:\n\tgo build\n")
        assertScalar("a: |\n  \tfoo\n", "\tfoo\n")
        assertScalar("a: |\n  x\n     \n  y\n", "x\n   \ny\n")
    }

    func testFoldedScalarKeepsBreaksAroundIndentedLines() {
        assertScalar("a: >\n  a\n\n    b\n  c\n", "a\n\n  b\nc\n")
        assertScalar("a: >\n  a\n    b\n\n    c\n\n  d\n", "a\n  b\n\n  c\n\nd\n")
    }

    func testKeepChompingCountsOnlyRealBlankLines() throws {
        assertScalar("a: |+\n  keep\n", "keep\n")
        assertScalar("a: |+\n  keep\n\n", "keep\n\n")
        assertScalar("a: |+\n\n", "\n")
    }

    func testBlockScalarHeaderOnNextLineAndExplicitIndent() {
        assertScalar("a:\n  |\n  text\n", "text\n")
        assertScalar("a: |2-\n      x\n     y\n", "    x\n   y")
        assertScalar("a: |2-\n    \n", "  ")
    }

    // MARK: - 纯量

    func testQuotesInsidePlainScalarsAreLiteral() throws {
        XCTAssertEqual(
            try YAMLToJSONLogic.parseYAML("a: he said \"hi # there\nb: don 't # c\nsay [x: y]"),
            .object([
                .init(key: "a", value: .string("he said \"hi")),
                .init(key: "b", value: .string("don 't")),
                .init(key: "say [x", value: .string("y]"))
            ])
        )
    }

    func testScalarTypesFollowCoreSchemaSpelling() throws {
        for text in ["nUll", "tRUE", "_1", "0X1F", "1\u{20E3}", "5\u{0301}", "1e_5", "1__x"] {
            XCTAssertEqual(try YAMLToJSONLogic.parseYAML(text), .string(text))
        }
        for (text, number) in [("1_", "1"), ("-0o17", "-15"), ("1.", "1.0"), ("+1.5E+3", "1.5e3"), ("00.10", "0.10")] {
            XCTAssertEqual(try YAMLToJSONLogic.parseYAML(text), .number(number))
        }
    }

    func testFlowPlainScalarsMayContainColons() throws {
        XCTAssertEqual(
            try YAMLToJSONLogic.convert("{http://x: 1, u: http://y:80/z, a:1, k}").filter { !$0.isWhitespace },
            #"{"http://x":1,"u":"http://y:80/z","a:1":null,"k":null}"#
        )
    }

    // MARK: - 组合字符与 BOM

    func testCombiningMarksNextToSyntaxCharacters() throws {
        let yaml = "\u{FEFF}\"\u{0301}k\": \"\u{0301}v\"\n's': ['\u{0301}', {\u{0301}: 1}]"
        guard case .object(let members) = try YAMLToJSONLogic.parseYAML(yaml),
              case .string(let value) = members[0].value else { return XCTFail("结构不符") }
        XCTAssertEqual(Array(members[0].key.unicodeScalars), ["\u{0301}", "k"])
        XCTAssertEqual(Array(value.unicodeScalars), ["\u{0301}", "v"])
        XCTAssertEqual(members[1], .init(key: "s", value: .array([
            .string("\u{0301}"), .object([.init(key: "\u{0301}", value: .number("1"))])
        ])))
    }

    // MARK: - 超出子集与非法输入

    func testUnsupportedSyntaxIsRejectedWithPosition() {
        assertYAMLParseError("a: &x 1", line: 1, column: 4)
        assertYAMLParseError("a: 1\nb: *x", line: 2, column: 4)
        assertYAMLParseError("- !!str 1", line: 1, column: 3)
        assertYAMLParseError("[1, *x]", line: 1, column: 5)
        assertYAMLParseError("%YAML 1.2\n---\na: 1", line: 1, column: 1)
        assertYAMLParseError("? a\n: b", line: 1, column: 1)
        assertYAMLParseError("---\n---\na: 1", line: 2, column: 1)
    }

    func testInvalidPlainScalarsAreRejected() {
        assertYAMLParseError("a: b: c", line: 1, column: 5)
        assertYAMLParseError("a: @x", line: 1, column: 4)
        assertYAMLParseError("a: `x`", line: 1, column: 4)
        assertYAMLParseError("a: %x", line: 1, column: 4)
        assertYAMLParseError("a: - b", line: 1, column: 4)
    }

    func testErrorColumnsPointAtTheProblem() {
        for newline in ["\n", "\r\n", "\r"] {
            assertYAMLParseError("x: 1\(newline)  \(newline)key: \"open", line: 3, column: 6)
        }
        assertYAMLParseError("key: \"a\\qb\"", line: 1, column: 9)
        assertYAMLParseError("- k: [1, 2", line: 1, column: 11)
        assertYAMLParseError("k: |x", line: 1, column: 4)
    }

    func testNestingBeyondLimitIsRejected() {
        let limit = JSONDocument.maxDepth
        assertYAMLParseError(String(repeating: "[", count: 100_000), line: 1, column: limit + 1)
        assertYAMLParseError(String(repeating: "- ", count: 100_000) + "x", line: 1, column: limit * 2 + 1)
    }

    // MARK: - 性能

    func testLongBlockScalarStaysLinear() throws {
        // 平方级拼接处理这个行数需要一分钟以上
        let body = String(repeating: "  some block text\n", count: 300_000)
        for style in ["|", ">"] {
            guard case .object(let members) = try YAMLToJSONLogic.parseYAML("a: \(style)\n\(body)"),
                  case .string(let text) = members[0].value else { return XCTFail("结构不符") }
            XCTAssertEqual(text.utf8.count, 300_000 * 16)
        }
    }

    func testDuplicateKeysAreRejectedWithPosition() {
        for (yaml, line, column) in [("a: 1\nb: 2\na: 3", 3, 1), ("x: {a: 1, \"a\": 2}", 1, 11)] {
            XCTAssertThrowsError(try YAMLToJSONLogic.convert(yaml)) { error in
                XCTAssertEqual(
                    error as? YAMLToJSONLogic.ParseError,
                    YAMLToJSONLogic.ParseError(message: "重复的键：a", line: line, column: column)
                )
            }
        }
        XCTAssertNoThrow(try YAMLToJSONLogic.convert("a: {k: 1}\nb: {k: 2}"))
    }
}
