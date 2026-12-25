import Foundation
import XCTest
@testable import DevTools

final class JSONToYAMLTests: XCTestCase {

    // MARK: - 辅助

    private func lines(_ items: [String]) -> String {
        items.joined(separator: "\n")
    }

    // MARK: - 基本转换

    func testConvertSimpleObject() throws {
        let json = "{\"name\":\"DevTools\",\"version\":1.2,\"enabled\":true,\"empty\":null}"
        let expected = lines([
            "name: DevTools",
            "version: 1.2",
            "enabled: true",
            "empty: null"
        ])
        XCTAssertEqual(try JSONToYAMLLogic.convert(json), expected)
    }

    func testConvertNestedStructures() throws {
        let json = "{\"users\":[{\"name\":\"Alice\",\"roles\":[\"admin\",\"editor\"]},{\"name\":\"Bob\",\"roles\":[]}]}"
        let expected = lines([
            "users:",
            "  - name: Alice",
            "    roles:",
            "      - admin",
            "      - editor",
            "  - name: Bob",
            "    roles: []"
        ])
        XCTAssertEqual(try JSONToYAMLLogic.convert(json), expected)
    }

    // MARK: - 字符串引用规则

    func testStringQuotingRules() throws {
        let json = "{\"a\":\"true\",\"b\":\"123\",\"c\":\"null\",\"d\":\"a: b\",\"e\":\"#tag\",\"f\":\" padded \",\"g\":\"\",\"h\":\"line1\\nline2\",\"i\":\"中文\",\"j\":\"https://example.com\",\"k\":\"C#\",\"l\":\"- dash\",\"m\":\"foo#bar\",\"n\":\"foo #bar\",\"o\":\"2024-01-01\",\"p\":\"0x10\",\"q\":\"say \\\"hi\\\"\"}"
        let expected = lines([
            "a: \"true\"",
            "b: \"123\"",
            "c: \"null\"",
            "d: \"a: b\"",
            "e: \"#tag\"",
            "f: \" padded \"",
            "g: \"\"",
            "h: \"line1\\nline2\"",
            "i: 中文",
            "j: https://example.com",
            "k: C#",
            "l: \"- dash\"",
            "m: foo#bar",
            "\"n\": \"foo #bar\"",
            "o: \"2024-01-01\"",
            "p: \"0x10\"",
            "q: \"say \\\"hi\\\"\""
        ])
        XCTAssertEqual(try JSONToYAMLLogic.convert(json), expected)
    }

    func testControlCharactersAndTabsAreEscaped() throws {
        let json = "{\"ctrl\":\"a\\u0001b\",\"tab\":\"x\\ty\",\"cr\":\"a\\rb\"}"
        let expected = lines([
            "ctrl: \"a\\u0001b\"",
            "tab: \"x\\ty\"",
            "cr: \"a\\rb\""
        ])
        XCTAssertEqual(try JSONToYAMLLogic.convert(json), expected)
    }

    // MARK: - 数组与嵌套

    func testNestedArraysAndArrayOfObjects() throws {
        XCTAssertEqual(
            try JSONToYAMLLogic.convert("[[1,2],[3,4]]"),
            lines(["- - 1", "  - 2", "- - 3", "  - 4"])
        )
        XCTAssertEqual(
            try JSONToYAMLLogic.convert("[{\"a\":1},{\"b\":[1]}]"),
            lines(["- a: 1", "- b:", "    - 1"])
        )
    }

    func testEmptyContainersInlineInNestedStructure() throws {
        let json = "{\"a\":{},\"b\":[],\"c\":[{}],\"d\":{\"x\":[]}}"
        let expected = lines([
            "a: {}",
            "b: []",
            "c:",
            "  - {}",
            "d:",
            "  x: []"
        ])
        XCTAssertEqual(try JSONToYAMLLogic.convert(json), expected)
    }

    func testEmptyContainersAndScalarRoots() throws {
        XCTAssertEqual(try JSONToYAMLLogic.convert("{}"), "{}")
        XCTAssertEqual(try JSONToYAMLLogic.convert("[]"), "[]")
        XCTAssertEqual(try JSONToYAMLLogic.convert("\"hello\""), "hello")
        XCTAssertEqual(try JSONToYAMLLogic.convert("42"), "42")
        XCTAssertEqual(try JSONToYAMLLogic.convert("null"), "null")
        XCTAssertEqual(try JSONToYAMLLogic.convert("\"true\""), "\"true\"")
    }

    func testKeyQuoting() throws {
        let json = "{\"a b\":1,\"a:b\":2,\"123\":3,\"true\":4,\"\":5}"
        let expected = lines([
            "a b: 1",
            "a:b: 2",
            "\"123\": 3",
            "\"true\": 4",
            "\"\": 5"
        ])
        XCTAssertEqual(try JSONToYAMLLogic.convert(json), expected)
    }

    // MARK: - 往返

    func testRoundTripPreservesValue() throws {
        let json = lines([
            "{",
            "  \"title\": \"DevTools: tools & more\",",
            "  \"nums\": [1, -2.5, 1e10, 0],",
            "  \"flags\": [true, false, null],",
            "  \"text\": \"line1\\nline2\\t\\\"quoted\\\" \\\\ slash\",",
            "  \"unicode\": \"中文 😀\",",
            "  \"nested\": {\"emptyArr\": [], \"emptyObj\": {}, \"arr\": [{\"k\": \"v\"}, [\"a\", \"b\"]]},",
            "  \"weird\": [\"\", \"  \", \"- x\", \"a: b\", \"#h\", \"yes\", \"007\", \"2024-01-01\", \"foo/bar?x=1&y=2\"]",
            "}"
        ])
        let original = try JSONFormatterLogic.parse(json)
        let yaml = try JSONToYAMLLogic.convert(json)
        let reparsed = try YAMLToJSONLogic.parseYAML(yaml)
        XCTAssertEqual(reparsed, original)
    }

    func testRoundTripReservedWordsAndSpecialStrings() throws {
        let values: [String] = [
            "true", "false", "null", "~", "yes", "no", "on", "off", "y", "n",
            ".inf", ".nan", "- dash", "? query", ": colon", "123", "0x10", "1_000",
            "2024-01-01", "C#", "foo#bar", "foo #bar", "a: b", "a:", "[x]", "{y}",
            "", " ", "line1\nline2", "\t", "中文 😀", "quote \" and \\ slash"
        ]
        let value: JSONFormatterLogic.Value = .object(values.enumerated().map { index, text in
            JSONFormatterLogic.Entry(key: "k\(index)", value: .string(text))
        })
        let yaml = JSONToYAMLLogic.emit(value)
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML(yaml), value, "YAML:\n\(yaml)")
    }

    // MARK: - 非法输入

    func testInvalidJSONThrowsParseError() {
        XCTAssertThrowsError(try JSONToYAMLLogic.convert("{bad")) { error in
            XCTAssertTrue(error is JSONFormatterLogic.ParseError)
        }
        XCTAssertThrowsError(try JSONToYAMLLogic.convert("")) { error in
            XCTAssertTrue(error is JSONFormatterLogic.ParseError)
        }
        XCTAssertThrowsError(try JSONToYAMLLogic.convert("{\"a\": 1,}")) { error in
            XCTAssertTrue(error is JSONFormatterLogic.ParseError)
        }
    }
}
