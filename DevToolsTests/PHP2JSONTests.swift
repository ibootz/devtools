import XCTest
@testable import DevTools

final class PHP2JSONTests: XCTestCase {

    func testShortArrayObjectPretty() throws {
        let input = "['name' => 'Alice', 'age' => 30, 'tags' => ['a', 'b']]"
        let expected = """
        {
          "name": "Alice",
          "age": 30,
          "tags": [
            "a",
            "b"
          ]
        }
        """
        XCTAssertEqual(try PHP2JSONLogic.convert(input), expected)
    }

    func testListsAndArrayFunction() throws {
        XCTAssertEqual(
            try PHP2JSONLogic.convert("[1, 'two', true, null, 3.5]", options: .init(prettyPrinted: false)),
            #"[1,"two",true,null,3.5]"#
        )
        XCTAssertEqual(
            try PHP2JSONLogic.convert("array('x', 'y')", options: .init(prettyPrinted: false)),
            #"["x","y"]"#
        )
        XCTAssertEqual(
            try PHP2JSONLogic.convert(
                "['a' => ['x', 'y'], 'b' => array('k' => true)]",
                options: .init(prettyPrinted: false)
            ),
            #"{"a":["x","y"],"b":{"k":true}}"#
        )
    }

    func testKeysNormalizationAndAutoIndex() throws {
        // 未写键时从最大整数键 + 1 递增
        XCTAssertEqual(
            try PHP2JSONLogic.convert("[2 => 'a', 'b']", options: .init(prettyPrinted: false)),
            #"{"2":"a","3":"b"}"#
        )
        // 规范整数字符串键按 PHP 规则转成整数键，连续 0..<n 输出数组
        XCTAssertEqual(
            try PHP2JSONLogic.convert("['0' => 'a', '1' => 'b']", options: .init(prettyPrinted: false)),
            #"["a","b"]"#
        )
        // 键顺序不连续或非 0 起始时输出对象，保留原始键顺序
        XCTAssertEqual(
            try PHP2JSONLogic.convert("[1 => 'b', 0 => 'a']", options: .init(prettyPrinted: false)),
            #"{"1":"b","0":"a"}"#
        )
        XCTAssertEqual(
            try PHP2JSONLogic.convert("[1 => 2, 0 => 3]", options: .init(prettyPrinted: false)),
            #"{"1":2,"0":3}"#
        )
        // 重复键后者覆盖前者（保留首次出现的位置）
        XCTAssertEqual(
            try PHP2JSONLogic.convert("['a' => 1, 'a' => 2]", options: .init(prettyPrinted: false)),
            #"{"a":2}"#
        )
    }

    func testStringEscapes() throws {
        // 单引号字符串仅识别 \\ 与 \'，其余反斜杠按字面保留
        let single = #"['s' => 'it\'s \\ ok \n']"#
        XCTAssertEqual(
            try PHP2JSONLogic.convert(single, options: .init(prettyPrinted: false)),
            #"{"s":"it's \\ ok \\n"}"#
        )
        // 双引号字符串支持 \n \t \" \\ \xHH \u{XXXX}
        let double = #"['d' => "line1\nline2\t\"q\" \\ \x41 \u{1F600}"]"#
        XCTAssertEqual(
            try PHP2JSONLogic.convert(double, options: .init(prettyPrinted: false)),
            #"{"d":"line1\nline2\t\"q\" \\ A 😀"}"#
        )
    }

    func testCommentsPrefixSuffixAndTrailingCommas() throws {
        let input = "<?php array( 'i' => -42, 'h' => 0x1A, 'f' => 1.5, 'e' => 1e3, 'T' => TRUE, 'n' => Null, /* comment */ 'x' => 1, // end\n ) ?>"
        let expected = """
        {
          "i": -42,
          "h": 26,
          "f": 1.5,
          "e": 1000.0,
          "T": true,
          "n": null,
          "x": 1
        }
        """
        XCTAssertEqual(try PHP2JSONLogic.convert(input), expected)

        // CRLF 换行下的行注释与空白
        let crlf = "<?php\r\n// comment\r\n[\r\n  'a' => 1, // c\r\n  'b' => 2,\r\n]\r\n"
        XCTAssertEqual(
            try PHP2JSONLogic.convert(crlf, options: .init(prettyPrinted: false)),
            #"{"a":1,"b":2}"#
        )

        XCTAssertEqual(try PHP2JSONLogic.convert("[1, 2, ]", options: .init(prettyPrinted: false)), "[1,2]")
        XCTAssertEqual(try PHP2JSONLogic.convert("[]", options: .init(prettyPrinted: false)), "[]")
        XCTAssertEqual(try PHP2JSONLogic.convert("array()", options: .init(prettyPrinted: false)), "[]")
    }

    func testNumbersAndBooleans() throws {
        XCTAssertEqual(
            try PHP2JSONLogic.convert("[1., .5, 1e3, +3, -0]", options: .init(prettyPrinted: false)),
            "[1.0,0.5,1000.0,3,0]"
        )
        XCTAssertEqual(
            try PHP2JSONLogic.convert("[-0x10, 0XFF]", options: .init(prettyPrinted: false)),
            "[-16,255]"
        )
    }

    func testFloatKeysOutsideInt64RangeThrow() throws {
        let compact = PHP2JSONLogic.Options(prettyPrinted: false)
        for (input, raw) in [("[1e30 => 1]", "1e+30"), ("[-1e30 => 1]", "-1e+30"), ("[9223372036854775808 => 1]", "9.223372036854776e+18")] {
            XCTAssertThrowsError(try PHP2JSONLogic.convert(input), input) { error in
                guard case .invalidSyntax(let message, _)? = error as? PHP2JSONLogic.ParseError else {
                    return XCTFail("错误类型不符：\(error)")
                }
                XCTAssertEqual(message, "无效的数组键 '\(raw)'")
            }
        }
        // 范围内的浮点键按 PHP 规则向零截断
        XCTAssertEqual(try PHP2JSONLogic.convert("[1.9 => 'a', -1.9 => 'b']", options: compact), #"{"1":"a","-1":"b"}"#)
        XCTAssertEqual(try PHP2JSONLogic.convert("[-9223372036854775808.0 => 1]", options: compact), #"{"-9223372036854775808":1}"#)
    }

    func testParseStructureAndErrors() throws {
        let value = try PHP2JSONLogic.parse("[1, 'a', ['k' => true]]")
        XCTAssertEqual(
            value,
            .array([
                .number("1"),
                .string("a"),
                .object([JSONMember(key: "k", value: .bool(true))]),
            ])
        )

        XCTAssertThrowsError(try PHP2JSONLogic.convert("   ")) { error in
            XCTAssertEqual(error as? PHP2JSONLogic.ParseError, .emptyInput)
        }
        XCTAssertThrowsError(try PHP2JSONLogic.convert("/* abc")) { error in
            XCTAssertEqual(
                error as? PHP2JSONLogic.ParseError,
                .invalidSyntax("块注释未闭合", offset: 0)
            )
        }
        XCTAssertThrowsError(try PHP2JSONLogic.convert("@")) { error in
            XCTAssertEqual(
                error as? PHP2JSONLogic.ParseError,
                .invalidSyntax("意外的字符 '@'", offset: 0)
            )
        }
    }

    func testIntegerLiteralForms() throws {
        XCTAssertEqual(
            try compact("[0x1F, 0b101, 0B1, 0o17, 0O7, 017, 1_000, 0]"),
            "[31,5,1,15,7,15,1000,0]"
        )
        assertSyntaxError("[1, 09]", "无效的八进制数字", offset: 4)
    }

    /// 双引号字符串里的 \xHH 与八进制转义是字节，几个字节拼成一个 UTF-8 字符。
    func testDoubleQuotedByteEscapes() throws {
        XCTAssertEqual(try compact(#""\xE4\xB8\xAD\u{4e2d}\101\X41""#), "\"中中AA\"")
        XCTAssertEqual(try compact(#""\344\270\255""#), "\"中\"")
        assertSyntaxError(#""\xff""#, "字符串不是合法的 UTF-8", offset: 0)
    }

    /// 键 PHP_INT_MAX 之后再追加，PHP 抛 “Cannot add element to the array as the next element is already occupied”。
    func testAppendAfterMaximumIndex() throws {
        assertSyntaxError("[9223372036854775807 => 1, 2]", "无法追加元素：下一个整数键已被占用", offset: 27)
        XCTAssertEqual(try compact("[9223372036854775807 => 1]"), #"{"9223372036854775807":1}"#)
    }

    /// PHP 按字节比较键，é 的两种 Unicode 写法是两个键。
    func testKeysCompareByBytes() throws {
        let output = try compact("['\u{e9}' => 1, 'e\u{301}' => 2]")
        XCTAssertEqual(Array(output.utf8), Array("{\"\u{e9}\":1,\"e\u{301}\":2}".utf8))
    }

    func testDeepNestingOnSmallStack() throws {
        let nested = { (depth: Int) in String(repeating: "[", count: depth) + String(repeating: "]", count: depth) }
        let output = try onSmallStack { try PHP2JSONLogic.convert(nested(2000), options: .init(prettyPrinted: false)) }
        XCTAssertEqual(output, nested(2000))
        for depth in [2001, 50_000] {
            XCTAssertThrowsError(try onSmallStack { try PHP2JSONLogic.convert(nested(depth)) }) { error in
                XCTAssertEqual(error as? PHP2JSONLogic.ParseError, .invalidSyntax("嵌套超过 2000 层", offset: 2000))
            }
        }
    }

    func testManyElementsScale() throws {
        let list = "[" + (0..<150_000).map(String.init).joined(separator: ",") + "]"
        try assertScales { XCTAssertEqual(try compact(list), list) }
    }

    private func compact(_ input: String) throws -> String {
        try PHP2JSONLogic.convert(input, options: .init(prettyPrinted: false))
    }

    private func assertSyntaxError(
        _ input: String, _ message: String, offset: Int, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try PHP2JSONLogic.convert(input), file: file, line: line) { error in
            XCTAssertEqual(
                error as? PHP2JSONLogic.ParseError, .invalidSyntax(message, offset: offset), file: file, line: line
            )
        }
    }
}
