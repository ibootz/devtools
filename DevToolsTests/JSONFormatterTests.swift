import Foundation
import XCTest
@testable import DevTools

final class JSONFormatterTests: XCTestCase {

    // MARK: - 辅助

    private func lines(_ items: [String]) -> String {
        items.joined(separator: "\n")
    }

    private func assertParseError(
        _ input: String,
        line expectedLine: Int,
        column expectedColumn: Int,
        message expectedMessage: String? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try JSONDocument.parse(input, duplicateKeys: .keepAll), file: file, line: line) { error in
            guard let parseError = error as? JSONParseError else {
                XCTFail("错误类型应为 JSONParseError，实际为 \(type(of: error))", file: file, line: line)
                return
            }
            XCTAssertEqual(parseError.line, expectedLine, file: file, line: line)
            XCTAssertEqual(parseError.column, expectedColumn, file: file, line: line)
            if let expectedMessage {
                XCTAssertEqual(parseError.message, expectedMessage, file: file, line: line)
                XCTAssertEqual(
                    parseError.errorDescription,
                    "第 \(expectedLine) 行第 \(expectedColumn) 列：\(expectedMessage)",
                    file: file,
                    line: line
                )
            }
        }
    }

    // MARK: - format

    func testFormatBasicTwoSpaces() throws {
        let input = "{\"b\":1,\"a\":[1,2,{\"c\":true}]}"
        let expected = lines([
            "{",
            "  \"b\": 1,",
            "  \"a\": [",
            "    1,",
            "    2,",
            "    {",
            "      \"c\": true",
            "    }",
            "  ]",
            "}"
        ])
        XCTAssertEqual(try JSONFormatterLogic.format(input), expected)
    }

    func testFormatFourSpacesAndTab() throws {
        let fourSpaces = JSONFormatterLogic.Options(indentStyle: .fourSpaces)
        XCTAssertEqual(
            try JSONFormatterLogic.format("{\"a\":{\"b\":1}}", options: fourSpaces),
            lines(["{", "    \"a\": {", "        \"b\": 1", "    }", "}"])
        )

        let tab = JSONFormatterLogic.Options(indentStyle: .tab)
        XCTAssertEqual(
            try JSONFormatterLogic.format("{\"a\":[1]}", options: tab),
            lines(["{", "\t\"a\": [", "\t\t1", "\t]", "}"])
        )
    }

    func testFormatSortKeysRecursively() throws {
        let options = JSONFormatterLogic.Options(sortKeys: true)
        let input = "{\"b\":1,\"a\":2,\"c\":{\"z\":1,\"y\":2}}"
        let expected = lines([
            "{",
            "  \"a\": 2,",
            "  \"b\": 1,",
            "  \"c\": {",
            "    \"y\": 2,",
            "    \"z\": 1",
            "  }",
            "}"
        ])
        XCTAssertEqual(try JSONFormatterLogic.format(input, options: options), expected)
    }

    func testFormatEscapeNonASCII() throws {
        let options = JSONFormatterLogic.Options(escapeNonASCII: true)
        let input = "{\"name\":\"中文\",\"emoji\":\"😀\"}"
        let expected = lines([
            "{",
            "  \"name\": \"\\u4e2d\\u6587\",",
            "  \"emoji\": \"\\ud83d\\ude00\"",
            "}"
        ])
        XCTAssertEqual(try JSONFormatterLogic.format(input, options: options), expected)

        // 默认不转义非 ASCII 字符
        XCTAssertEqual(
            try JSONFormatterLogic.format("{\"name\":\"中文\"}"),
            lines(["{", "  \"name\": \"中文\"", "}"])
        )
    }

    func testFormatTopLevelScalarsAndEmptyContainers() throws {
        XCTAssertEqual(try JSONFormatterLogic.format("42"), "42")
        XCTAssertEqual(try JSONFormatterLogic.format("\"hi\""), "\"hi\"")
        XCTAssertEqual(try JSONFormatterLogic.format("true"), "true")
        XCTAssertEqual(try JSONFormatterLogic.format("null"), "null")
        XCTAssertEqual(try JSONFormatterLogic.format("[]"), "[]")
        XCTAssertEqual(try JSONFormatterLogic.format("{}"), "{}")
        XCTAssertEqual(try JSONFormatterLogic.format("[1,2]"), lines(["[", "  1,", "  2", "]"]))
    }

    // MARK: - minify

    func testMinify() throws {
        XCTAssertEqual(
            try JSONFormatterLogic.minify("{ \"b\" : 1, \"a\" : [1, 2] }"),
            "{\"b\":1,\"a\":[1,2]}"
        )
        let sorted = JSONFormatterLogic.Options(sortKeys: true)
        XCTAssertEqual(
            try JSONFormatterLogic.minify("{ \"b\" : 1, \"a\" : [1, 2] }", options: sorted),
            "{\"a\":[1,2],\"b\":1}"
        )
    }

    func testMinifyDuplicateKeysPreserved() throws {
        XCTAssertEqual(
            try JSONFormatterLogic.minify("{\"a\":1,\"a\":2}"),
            "{\"a\":1,\"a\":2}"
        )
    }

    // MARK: - validate

    func testValidateReportsTypeAndSummary() throws {
        let objectInfo = try JSONFormatterLogic.validate("{\"a\":1,\"b\":2}")
        XCTAssertEqual(objectInfo.valueType, "Object")
        XCTAssertEqual(objectInfo.summary, "有效的 JSON：对象（2 个键）")

        let arrayInfo = try JSONFormatterLogic.validate("[1,2,3]")
        XCTAssertEqual(arrayInfo.valueType, "Array")
        XCTAssertEqual(arrayInfo.summary, "有效的 JSON：数组（3 个元素）")

        XCTAssertEqual(try JSONFormatterLogic.validate("\"x\"").valueType, "String")
        XCTAssertEqual(try JSONFormatterLogic.validate("12.5").valueType, "Number")
        XCTAssertEqual(try JSONFormatterLogic.validate("true").valueType, "Boolean")
        XCTAssertEqual(try JSONFormatterLogic.validate("null").valueType, "Null")
    }

    func testValidateInvalidJSONReportsLineAndColumn() {
        assertParseError(
            "{\n  \"a\": 1,\n  \"b\": }\n",
            line: 3,
            column: 8,
            message: "意外的字符 '}'"
        )
        assertParseError("{\"a\":1} x", line: 1, column: 9, message: "JSON 值之后存在多余内容")

        XCTAssertThrowsError(try JSONFormatterLogic.validate("{\"a\": }")) { error in
            let description = (error as? LocalizedError)?.errorDescription
            XCTAssertNotNil(description)
            XCTAssertTrue(description?.hasPrefix("第 1 行第 ") ?? false)
        }
    }

    // MARK: - 字符串与数字

    func testStringEscapesAndSurrogatePairs() throws {
        let input = "\"\\u4e2d\\u6587\\ud83d\\ude00\\n\\t\\\"\\\\\\/\""
        XCTAssertEqual(
            try JSONFormatterLogic.minify(input),
            "\"中文😀\\n\\t\\\"\\\\/\""
        )

        // 字符串往返：解析后再格式化，语义保持一致
        let value = try JSONDocument.parse("\"a\\nb\\t\\\"c\\\"\\u4e2d\"", duplicateKeys: .keepAll)
        XCTAssertEqual(value, .string("a\nb\t\"c\"中"))
        XCTAssertEqual(try JSONFormatterLogic.minify("\"a\\nb\\t\\\"c\\\"\\u4e2d\""), "\"a\\nb\\t\\\"c\\\"中\"")
    }

    func testStringsStartingWithCombiningMark() throws {
        let input = "{\"\u{0301}k\":\"\u{0301}v\",\"n\":\"a\u{0301}\"}"
        XCTAssertEqual(try JSONFormatterLogic.minify(input), input)
    }

    func testNumberLiteralsPreserved() throws {
        let input = "{\"a\":1.0,\"b\":1e10,\"c\":-0,\"d\":123456789012345678901234567890}"
        XCTAssertEqual(try JSONFormatterLogic.minify(input), input)
    }

    func testParseRejectsMalformedStringsAndNumbers() {
        assertParseError("", line: 1, column: 1, message: "意外的输入结束：期望一个 JSON 值")
        XCTAssertThrowsError(try JSONDocument.parse("{\"a\":01}", duplicateKeys: .keepAll))
        XCTAssertThrowsError(try JSONDocument.parse("{\"a\":1,}", duplicateKeys: .keepAll))
        XCTAssertThrowsError(try JSONDocument.parse("[1,]", duplicateKeys: .keepAll))
        XCTAssertThrowsError(try JSONDocument.parse("\"a\nb\"", duplicateKeys: .keepAll))
        XCTAssertThrowsError(try JSONDocument.parse("\"abc", duplicateKeys: .keepAll))
        XCTAssertThrowsError(try JSONDocument.parse("\"\\ud83d\"", duplicateKeys: .keepAll))
        XCTAssertThrowsError(try JSONDocument.parse("{a: 1}", duplicateKeys: .keepAll))
        XCTAssertThrowsError(try JSONDocument.parse("tru", duplicateKeys: .keepAll))
    }

    // MARK: - serialize

    func testSerializeValueDirectly() throws {
        let value = try JSONDocument.parse("{\"b\":[1,true,null],\"a\":\"x\"}", duplicateKeys: .keepAll)
        XCTAssertEqual(
            JSONDocument.serialize(value, sortKeys: true),
            lines([
                "{",
                "  \"a\": \"x\",",
                "  \"b\": [",
                "    1,",
                "    true,",
                "    null",
                "  ]",
                "}"
            ])
        )
        XCTAssertEqual(
            JSONDocument.serialize(value, indent: nil, sortKeys: true),
            "{\"a\":\"x\",\"b\":[1,true,null]}"
        )
    }
}
