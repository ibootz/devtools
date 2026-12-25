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
}
