import XCTest
@testable import DevTools

final class JSONDocumentTests: XCTestCase {

    // MARK: - 辅助

    private func parse(_ text: String, _ policy: JSONDocument.DuplicateKeyPolicy = .keepAll) throws -> JSONValue {
        try JSONDocument.parse(text, duplicateKeys: policy)
    }

    private func assertError(
        _ text: String,
        _ message: String,
        at line: Int,
        _ column: Int,
        file: StaticString = #filePath,
        testLine: UInt = #line
    ) {
        XCTAssertThrowsError(try parse(text), file: file, line: testLine) { error in
            XCTAssertEqual(
                error as? JSONParseError,
                JSONParseError(message: message, line: line, column: column),
                file: file,
                line: testLine
            )
        }
    }

    // MARK: - 值

    func testParsesEveryValueKind() throws {
        XCTAssertEqual(
            try parse(" {\"z\": [null, true, false, -1.50E+3, \"s\"], \"a\": {}, \"e\": []}\r\n"),
            .object([
                JSONMember(key: "z", value: .array([.null, .bool(true), .bool(false), .number("-1.50E+3"), .string("s")])),
                JSONMember(key: "a", value: .object([])),
                JSONMember(key: "e", value: .array([])),
            ])
        )
    }

    func testNumbersKeepSourceText() throws {
        for text in ["0", "-0", "1.0", "1e10", "1E-05", "0.10", "123456789012345678901234567890", "-9223372036854775809", "1e999"] {
            XCTAssertEqual(try parse(text), .number(text))
        }
    }

    func testDuplicateKeyPolicies() throws {
        let text = #"{"a":1,"b":2,"a":3,"\u0061":4}"#
        XCTAssertEqual(
            JSONDocument.serialize(try parse(text, .keepAll), indent: nil),
            #"{"a":1,"b":2,"a":3,"a":4}"#
        )
        XCTAssertEqual(
            JSONDocument.serialize(try parse(text, .lastWins), indent: nil),
            #"{"a":4,"b":2}"#
        )
        // 策略对嵌套对象同样生效，不同层的同名键互不影响
        XCTAssertEqual(
            JSONDocument.serialize(try parse(#"[{"a":{"a":1,"a":2}}]"#, .lastWins), indent: nil),
            #"[{"a":{"a":2}}]"#
        )
    }

    // MARK: - 字符串

    func testEscapes() throws {
        XCTAssertEqual(try parse(#""\"\\\/\b\f\n\r\t\u4e2d\u00E9""#), .string("\"\\/\u{08}\u{0C}\n\r\t中é"))
    }

    func testSurrogatePairs() throws {
        XCTAssertEqual(try parse(#""\ud83d\ude00""#), .string("😀"))
        XCTAssertEqual(try parse(#""\uDBFF\uDFFF""#), .string("\u{10FFFF}"))
        XCTAssertEqual(try parse("\"😀\""), .string("😀"))

        let message = "无效的代理项转义"
        assertError(#""\ud83d""#, message, at: 1, 8)
        assertError(#""\ude00""#, message, at: 1, 8)
        assertError(#""\ud83dx""#, message, at: 1, 8)
        assertError(#""\ud83d\n""#, message, at: 1, 9)
        assertError(#""\ud83d\u0041""#, message, at: 1, 14)
        assertError(#""\ud83d\ud83d""#, message, at: 1, 14)
        assertError(#"{"\ud83d":1}"#, message, at: 1, 9)
    }

    func testCombiningMarksNextToSyntaxCharacters() throws {
        // 组合字符会与前一个引号、反斜杠并成同一个 Character
        let value = try parse("[\"\u{0301}a\",{\"\u{0301}k\":\"\\\\\u{0301}\"}]")
        guard case .array(let items) = value, case .string(let first) = items[0],
              case .object(let members) = items[1], case .string(let nested) = members[0].value else {
            return XCTFail("结构不符：\(value)")
        }
        // String 的 == 按规范等价比较，这里逐标量比较
        XCTAssertEqual(Array(first.unicodeScalars), ["\u{0301}", "a"])
        XCTAssertEqual(Array(members[0].key.unicodeScalars), ["\u{0301}", "k"])
        XCTAssertEqual(Array(nested.unicodeScalars), ["\\", "\u{0301}"])
    }

    // MARK: - 错误

    func testErrorPositionsAcrossLineEndings() {
        for newline in ["\n", "\r\n", "\r"] {
            assertError(["{", "  \"a\": 1,", "  \"b\": }"].joined(separator: newline), "意外的字符 '}'", at: 3, 8)
            assertError(["[1,", "", "\"x"].joined(separator: newline), "字符串未闭合", at: 3, 3)
            assertError("[\"a\(newline)b\"]", "字符串中包含未转义的控制字符", at: 1, 4)
        }
        assertError("\r\n\r\n", "意外的输入结束：期望一个 JSON 值", at: 3, 1)
        // 列按 Unicode 标量计数
        assertError("[\"e\u{0301}😀\" 1]", "期望 ',' 或 ']'", at: 1, 8)
    }

    func testMalformedInputs() {
        assertError("", "意外的输入结束：期望一个 JSON 值", at: 1, 1)
        assertError("  ", "意外的输入结束：期望一个 JSON 值", at: 1, 3)
        assertError("{", "意外的输入结束：对象未闭合", at: 1, 2)
        assertError("{\"a\":1", "意外的输入结束：对象未闭合", at: 1, 7)
        assertError("{\"a\":1,}", "对象的键必须使用双引号字符串", at: 1, 8)
        assertError("{a:1}", "对象的键必须使用双引号字符串", at: 1, 2)
        assertError("{\"a\" 1}", "期望 ':'", at: 1, 6)
        assertError("{\"a\":1 \"b\":2}", "期望 ',' 或 '}'", at: 1, 8)
        assertError("[1", "意外的输入结束：数组未闭合", at: 1, 3)
        assertError("[1,]", "意外的字符 ']'", at: 1, 4)
        assertError("[1 2]", "期望 ',' 或 ']'", at: 1, 4)
        assertError("[1}", "期望 ',' 或 ']'", at: 1, 3)
        assertError("tru", "无效的字面量（期望 true/false/null）", at: 1, 4)
        assertError("nulL", "无效的字面量（期望 true/false/null）", at: 1, 4)
        assertError("1 2", "JSON 值之后存在多余内容", at: 1, 3)
        assertError("'a'", "意外的字符 '''", at: 1, 1)
        assertError("\u{FEFF}{}", "意外的字符 '\u{FEFF}'", at: 1, 1)

        assertError("\"abc", "字符串未闭合", at: 1, 5)
        assertError("\"abc\\", "字符串未闭合", at: 1, 6)
        assertError(#""\x""#, "无效的转义序列", at: 1, 3)
        assertError(#""\u12G4""#, "无效的 Unicode 转义", at: 1, 6)
        assertError(#""\u12"#, "无效的 Unicode 转义", at: 1, 6)
        assertError("\"\\u１234\"", "无效的 Unicode 转义", at: 1, 4)
        assertError("\"\t\"", "字符串中包含未转义的控制字符", at: 1, 2)

        assertError("-", "无效的数字", at: 1, 2)
        assertError("-a", "无效的数字", at: 1, 2)
        assertError("01", "无效的数字：不允许前导零", at: 1, 2)
        assertError("1.", "无效的数字：小数点后缺少数字", at: 1, 3)
        assertError("1.e5", "无效的数字：小数点后缺少数字", at: 1, 3)
        assertError("1e+", "无效的数字：指数部分缺少数字", at: 1, 4)
        assertError("+1", "意外的字符 '+'", at: 1, 1)
        assertError(".5", "意外的字符 '.'", at: 1, 1)
    }

    func testDeepNesting() throws {
        let depth = 2000
        let arrays = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
        XCTAssertEqual(JSONDocument.serialize(try parse(arrays), indent: nil), arrays)
        let objects = String(repeating: "{\"a\":", count: depth) + "1" + String(repeating: "}", count: depth)
        XCTAssertEqual(JSONDocument.serialize(try parse(objects, .lastWins), indent: nil), objects)
    }

    // MARK: - 序列化

    func testSerializeLayouts() throws {
        let value = try parse(#"{"b":[1,{"y":[],"x":{}}],"a":"s"}"#)
        XCTAssertEqual(JSONDocument.serialize(value), """
        {
          "b": [
            1,
            {
              "y": [],
              "x": {}
            }
          ],
          "a": "s"
        }
        """)
        XCTAssertEqual(
            JSONDocument.serialize(value, indent: "\t", sortKeys: true),
            "{\n\t\"a\": \"s\",\n\t\"b\": [\n\t\t1,\n\t\t{\n\t\t\t\"x\": {},\n\t\t\t\"y\": []\n\t\t}\n\t]\n}"
        )
        XCTAssertEqual(JSONDocument.serialize(value, indent: nil), #"{"b":[1,{"y":[],"x":{}}],"a":"s"}"#)
    }

    func testSortKeysKeepsDuplicateOrder() throws {
        XCTAssertEqual(
            JSONDocument.serialize(try parse(#"{"b":0,"a":2,"a":1}"#), indent: nil, sortKeys: true),
            #"{"a":2,"a":1,"b":0}"#
        )
    }

    func testSerializeEscaping() {
        let value = JSONValue.string("\"\\/\u{08}\u{0C}\n\r\t\u{01}\u{1F}~\u{7F}é中😀")
        XCTAssertEqual(
            JSONDocument.serialize(value),
            #""\"\\/\b\f\n\r\t\u0001\u001f~"# + "\u{7F}é中😀\""
        )
        XCTAssertEqual(
            JSONDocument.serialize(value, escapeNonASCII: true),
            #""\"\\/\b\f\n\r\t\u0001\u001f~\u007f\u00e9\u4e2d\ud83d\ude00""#
        )
    }

    // MARK: - 嵌套上限与键的比较

    func testNestingBeyondLimitIsRejected() throws {
        let limit = JSONDocument.maxDepth
        XCTAssertNoThrow(try parse(String(repeating: "[", count: limit) + String(repeating: "]", count: limit)))
        assertError(String(repeating: "[", count: limit + 1), "嵌套超过 2000 层", at: 1, limit + 1)
        assertError(String(repeating: "{\"a\":", count: 100_000), "嵌套超过 2000 层", at: 1, limit * 5 + 1)
        // 并列的容器不累计层数
        XCTAssertNoThrow(try parse("[" + String(repeating: "[],{},", count: limit) + "0]"))
    }

    func testLastWinsComparesKeysByScalars() throws {
        let text = "{\"\u{E9}\":1,\"e\u{0301}\":2,\"\u{E9}\":3}"
        XCTAssertEqual(
            Array(JSONDocument.serialize(try parse(text, .lastWins), indent: nil).unicodeScalars),
            Array("{\"\u{E9}\":3,\"e\u{0301}\":2}".unicodeScalars)
        )
    }
}
