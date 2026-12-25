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
        let original = try JSONDocument.parse(json, duplicateKeys: .keepAll)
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
        let value: JSONValue = .object(values.enumerated().map { index, text in
            JSONMember(key: "k\(index)", value: .string(text))
        })
        let yaml = JSONToYAMLLogic.emit(value)
        XCTAssertEqual(try YAMLToJSONLogic.parseYAML(yaml), value, "YAML:\n\(yaml)")
    }

    // MARK: - 非法输入

    func testInvalidJSONThrowsParseError() {
        XCTAssertThrowsError(try JSONToYAMLLogic.convert("{bad")) { error in
            XCTAssertTrue(error is JSONParseError)
        }
        XCTAssertThrowsError(try JSONToYAMLLogic.convert("")) { error in
            XCTAssertTrue(error is JSONParseError)
        }
        XCTAssertThrowsError(try JSONToYAMLLogic.convert("{\"a\": 1,}")) { error in
            XCTAssertTrue(error is JSONParseError)
        }
    }

    // MARK: - 其他 YAML 解析器会读错的字符串

    func testQuotesStringsReadDifferentlyByYAML11() {
        for text in ["<<", "=", "12:30", "1:30:45.5", "2024-1-5", "0xFFFFFFFFFFFFFFFFFF", "+0x1F"] {
            XCTAssertEqual(JSONToYAMLLogic.emit(.string(text)), "\"\(text)\"")
        }
        for text in ["1.2.3", "192.168.1.1", "3306:tcp", "a=b", "2024-Q1"] {
            XCTAssertEqual(JSONToYAMLLogic.emit(.string(text)), text)
        }
    }

    func testEscapesNonPrintableScalars() {
        XCTAssertEqual(JSONToYAMLLogic.emit(.string("\u{80}\u{9F}\u{FEFF}\u{FFFF}\u{7F}")), #""\u0080\u009f\ufeff\uffff\u007f""#)
    }

    func testCombiningMarksDoNotHideSyntax() throws {
        for text in ["\"\u{0301}x", "a: \u{0301}b", "a \u{0301}#", "[\u{0301}", "\u{0301}", "a,\u{0301}", "\\\u{0301}"] {
            let yaml = JSONToYAMLLogic.emit(.object([JSONMember(key: text, value: .string(text))]))
            guard case .object(let members) = try YAMLToJSONLogic.parseYAML(yaml),
                  case .string(let value)? = members.first?.value else { return XCTFail(yaml) }
            XCTAssertEqual(Array(members[0].key.unicodeScalars), Array(text.unicodeScalars))
            XCTAssertEqual(Array(value.unicodeScalars), Array(text.unicodeScalars))
        }
    }

    func testDuplicateKeysKeepTheLastValue() throws {
        XCTAssertEqual(try JSONToYAMLLogic.convert(#"{"a":1,"b":2,"a":3}"#), "a: 3\nb: 2")
    }
}
