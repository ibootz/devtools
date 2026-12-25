import XCTest
@testable import DevTools

final class PHPUnserializerTests: XCTestCase {

    func testAssociativeArrayPretty() throws {
        let input = #"a:3:{s:4:"name";s:6:"张三";s:3:"age";i:30;s:7:"enabled";b:1;}"#
        let expected = """
        {
          "name": "张三",
          "age": 30,
          "enabled": true
        }
        """
        XCTAssertEqual(try PHPUnserializerLogic.convert(input), expected)
    }

    func testListAndNestedArray() throws {
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(
                #"a:3:{i:0;s:1:"a";i:1;a:2:{i:0;i:1;i:1;i:2;}i:2;N;}"#,
                options: .init(prettyPrinted: false)
            ),
            #"["a",[1,2],null]"#
        )
        let prettyExpected = """
        [
          "a",
          "b"
        ]
        """
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(#"a:2:{i:0;s:1:"a";i:1;s:1:"b";}"#),
            prettyExpected
        )
        XCTAssertEqual(try PHPUnserializerLogic.convert("a:0:{}"), "[]")
    }

    func testByteLengthsAndRawQuotes() throws {
        // 字符串内容原样读取：内部可含引号与反斜杠
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(#"s:5:"a"b\c";"#, options: .init(prettyPrinted: false)),
            #""a\"b\\c""#
        )
        // 长度按 UTF-8 字节数（中文 6 字节、emoji 4 字节）
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(#"s:6:"中文";"#, options: .init(prettyPrinted: false)),
            #""中文""#
        )
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(#"s:4:"😀";"#, options: .init(prettyPrinted: false)),
            #""😀""#
        )
    }

    func testObjectAndClassNameOptions() throws {
        let input = #"O:8:"stdClass":2:{s:1:"a";i:1;s:1:"b";s:1:"x";}"#
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(input, options: .init(prettyPrinted: false)),
            #"{"a":1,"b":"x"}"#
        )
        let withClass = """
        {
          "__class": "stdClass",
          "a": 1,
          "b": "x"
        }
        """
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(input, options: .init(prettyPrinted: true, includeClassName: true)),
            withClass
        )
        // 嵌套对象同样保留类名；私有属性名中的 NUL 字节保留为 \u0000
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(
                #"a:1:{s:3:"obj";O:8:"stdClass":1:{s:1:"v";i:2;}}"#,
                options: .init(prettyPrinted: false, includeClassName: true)
            ),
            #"{"obj":{"__class":"stdClass","v":2}}"#
        )
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(
                "O:3:\"Foo\":1:{s:6:\"\u{0}Foo\u{0}x\";i:5;}",
                options: .init(prettyPrinted: false, includeClassName: true)
            ),
            #"{"__class":"Foo","\u0000Foo\u0000x":5}"#
        )
    }

    func testNumericKeysNormalization() throws {
        // 字符串键 "0" 按 PHP 规则视作整数键，连续时输出数组
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(#"a:1:{s:1:"0";s:1:"a";}"#, options: .init(prettyPrinted: false)),
            #"["a"]"#
        )
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(#"a:2:{s:1:"0";s:1:"a";s:1:"1";s:1:"b";}"#),
            """
            [
              "a",
              "b"
            ]
            """
        )
        // 键不连续 → 对象，保留原键顺序
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(#"a:2:{i:0;s:1:"a";i:2;s:1:"b";}"#, options: .init(prettyPrinted: false)),
            #"{"0":"a","2":"b"}"#
        )
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(
                #"a:2:{s:2:"-1";s:1:"a";s:1:"1";s:1:"b";}"#,
                options: .init(prettyPrinted: false)
            ),
            #"{"-1":"a","1":"b"}"#
        )
    }

    func testScalarsWhitespaceAndFloats() throws {
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(
                "a:5:{i:0;d:1.5;i:1;d:1;i:2;i:-42;i:3;d:0.1;i:4;d:1e+20;}",
                options: .init(prettyPrinted: false)
            ),
            "[1.5,1.0,-42,0.1,1e+20]"
        )
        XCTAssertEqual(
            try PHPUnserializerLogic.convert("a:3:{i:0;b:0;i:1;N;i:2;i:-7;}", options: .init(prettyPrinted: false)),
            "[false,null,-7]"
        )
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(
                "a:4:{i:0;d:1.5;i:1;d:1;i:2;d:1.0E+25;i:3;d:-0.001;}",
                options: .init(prettyPrinted: false)
            ),
            "[1.5,1.0,1e+25,-0.001]"
        )
        // 前导与尾随空白
        XCTAssertEqual(
            try PHPUnserializerLogic.convert(" i:1; \n", options: .init(prettyPrinted: false)),
            "1"
        )
    }

    func testMalformedInputErrors() throws {
        XCTAssertThrowsError(try PHPUnserializerLogic.convert("   ")) { error in
            XCTAssertEqual(error as? PHPUnserializerLogic.ParseError, .emptyInput)
        }
        XCTAssertThrowsError(try PHPUnserializerLogic.convert("x:1;")) { error in
            XCTAssertEqual(
                error as? PHPUnserializerLogic.ParseError,
                .syntaxError("不支持的序列化类型 'x'", offset: 0)
            )
        }
        XCTAssertThrowsError(try PHPUnserializerLogic.convert("i:1;xyz")) { error in
            XCTAssertEqual(
                error as? PHPUnserializerLogic.ParseError,
                .syntaxError("末尾存在多余内容", offset: 4)
            )
        }
        XCTAssertThrowsError(try PHPUnserializerLogic.convert("i:1")) { error in
            XCTAssertEqual(
                error as? PHPUnserializerLogic.ParseError,
                .syntaxError("缺少终止符 ';'", offset: 2)
            )
        }
        XCTAssertThrowsError(try PHPUnserializerLogic.convert("a:2:{i:0;i:1;}")) { error in
            XCTAssertEqual(
                error as? PHPUnserializerLogic.ParseError,
                .syntaxError("元素个数少于声明的个数", offset: 13)
            )
        }
        XCTAssertThrowsError(try PHPUnserializerLogic.convert("a:1:{i:0;i:1;")) { error in
            XCTAssertEqual(
                error as? PHPUnserializerLogic.ParseError,
                .syntaxError("意外的输入结束，期望 '}'", offset: 13)
            )
        }
        XCTAssertThrowsError(try PHPUnserializerLogic.convert("a:1:{b:1;i:1;}")) { error in
            XCTAssertEqual(
                error as? PHPUnserializerLogic.ParseError,
                .syntaxError("数组键必须是 i 或 s 类型", offset: 5)
            )
        }
        XCTAssertThrowsError(try PHPUnserializerLogic.convert("d:INF;")) { error in
            XCTAssertEqual(
                error as? PHPUnserializerLogic.ParseError,
                .nonFiniteNumber("INF", offset: 0)
            )
        }
        XCTAssertThrowsError(try PHPUnserializerLogic.convert("s:2:\"中\";")) { error in
            XCTAssertEqual(error as? PHPUnserializerLogic.ParseError, .invalidUTF8(offset: 5))
        }
        XCTAssertThrowsError(try PHPUnserializerLogic.convert("s:5:\"ab\";")) { error in
            XCTAssertEqual(
                error as? PHPUnserializerLogic.ParseError,
                .syntaxError("字符串长度 5 超出输入范围", offset: 5)
            )
        }
    }

    func testRejectsHexadecimalFloat() throws {
        for raw in ["0x1p3", "0X10"] {
            XCTAssertThrowsError(try PHPUnserializerLogic.convert("d:\(raw);")) { error in
                XCTAssertEqual(error as? PHPUnserializerLogic.ParseError, .syntaxError("无效的浮点数 '\(raw)'", offset: 0))
            }
        }
    }

    /// PHP 按字节比较键，é 的两种 Unicode 写法是两个键。
    func testKeysCompareByBytes() throws {
        let output = try PHPUnserializerLogic.convert(
            "a:2:{s:2:\"\u{e9}\";i:1;s:3:\"e\u{301}\";i:2;}", options: .init(prettyPrinted: false)
        )
        XCTAssertEqual(Array(output.utf8), Array("{\"\u{e9}\":1,\"e\u{301}\":2}".utf8))
    }

    func testDeepNestingOnSmallStack() throws {
        let nested = { (depth: Int) in
            String(repeating: "a:1:{i:0;", count: depth) + "N;" + String(repeating: "}", count: depth)
        }
        let output = try onSmallStack {
            try PHPUnserializerLogic.convert(nested(2000), options: .init(prettyPrinted: false))
        }
        XCTAssertEqual(output, String(repeating: "[", count: 2000) + "null" + String(repeating: "]", count: 2000))
        for depth in [2001, 50_000] {
            XCTAssertThrowsError(try onSmallStack { try PHPUnserializerLogic.convert(nested(depth)) }) { error in
                XCTAssertEqual(
                    error as? PHPUnserializerLogic.ParseError, .syntaxError("嵌套超过 2000 层", offset: 18_000)
                )
            }
        }
    }

    func testManyKeysScale() throws {
        let count = 60_000
        let members = (0..<count).map { index -> String in
            let key = "key\(index)"
            return "s:\(key.utf8.count):\"\(key)\";i:\(index);"
        }
        try assertScales {
            let output = try PHPUnserializerLogic.convert(
                "a:\(count):{\(members.joined())}", options: .init(prettyPrinted: false)
            )
            XCTAssertTrue(output.hasSuffix(#""key59999":59999}"#))
        }
    }
}
