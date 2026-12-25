import XCTest
@testable import DevTools

final class PHPSerializerTests: XCTestCase {

    func testObjectAndArray() throws {
        let objectJSON = #"{"name":"张三","age":30,"active":true,"score":1.5,"extra":null}"#
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(objectJSON),
            #"a:5:{s:4:"name";s:6:"张三";s:3:"age";i:30;s:6:"active";b:1;s:5:"score";d:1.5;s:5:"extra";N;}"#
        )
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(#"[1,"two",false,3.14]"#),
            #"a:4:{i:0;i:1;i:1;s:3:"two";i:2;b:0;i:3;d:3.14;}"#
        )
    }

    func testNestedAndEmptyContainers() throws {
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(#"{"a":[],"b":{}}"#),
            #"a:2:{s:1:"a";a:0:{}s:1:"b";a:0:{}}"#
        )
        XCTAssertEqual(try PHPSerializerLogic.serialize("[]"), "a:0:{}")
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(#"{"user":{"name":"A","tags":["x"]}}"#),
            #"a:1:{s:4:"user";a:2:{s:4:"name";s:1:"A";s:4:"tags";a:1:{i:0;s:1:"x";}}}"#
        )
    }

    func testStdClassOption() throws {
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(#"{"a":1,"b":"x"}"#, options: .init(objectsAsStdClass: true)),
            #"O:8:"stdClass":2:{s:1:"a";i:1;s:1:"b";s:1:"x";}"#
        )
        // 嵌套对象同样按 O: 输出；数组仍为 a:
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(
                #"{"a":{"b":1},"c":[{"d":2}]}"#,
                options: .init(objectsAsStdClass: true)
            ),
            #"O:8:"stdClass":2:{s:1:"a";O:8:"stdClass":1:{s:1:"b";i:1;}s:1:"c";a:1:{i:0;O:8:"stdClass":1:{s:1:"d";i:2;}}}"#
        )
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(
                #"{"a":1}"#,
                options: .init(objectsAsStdClass: true, className: "Foo")
            ),
            #"O:3:"Foo":1:{s:1:"a";i:1;}"#
        )
        // 关闭选项时对象与数组一样是 a:
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(#"{"a":1}"#, options: .init(objectsAsStdClass: false)),
            #"a:1:{s:1:"a";i:1;}"#
        )
    }

    func testStringByteLengths() throws {
        let json = #"{"q":"he said \"hi\"\\","cn":"中文","e":"😀"}"#
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(json),
            #"a:3:{s:1:"q";s:13:"he said "hi"\";s:2:"cn";s:6:"中文";s:1:"e";s:4:"😀";}"#
        )
        // PHP serialize 不对字符串内容做引号转义，只按 UTF-8 字节数写长度
        XCTAssertEqual(try PHPSerializerLogic.serialize(#""a\"b\\c""#), #"s:5:"a"b\c";"#)
    }

    func testNumbers() throws {
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(#"[1e3,1e20,9223372036854775807,9223372036854775808,-0,0]"#),
            #"a:6:{i:0;d:1000;i:1;d:1.0E+20;i:2;i:9223372036854775807;i:3;d:9.223372036854776E+18;i:4;i:0;i:5;i:0;}"#
        )
        XCTAssertEqual(try PHPSerializerLogic.serializeNumber("42"), "i:42;")
        XCTAssertEqual(try PHPSerializerLogic.serializeNumber("-7"), "i:-7;")
        XCTAssertEqual(try PHPSerializerLogic.serializeNumber("1.5"), "d:1.5;")
    }

    /// 期望值取自 PHP 8.4 的 `serialize()`。
    func testFloatsAreWrittenLikePHP() throws {
        let expected = [
            "1e15": "1000000000000000", "1e17": "1.0E+17", "123456789012345680.0": "1.2345678901234568E+17",
            "1.5e-7": "1.5E-7", "0.0001": "0.0001", "0.00001": "1.0E-5", "-0.0": "-0",
            "1.25e20": "1.25E+20", "123456789012345.6": "123456789012345.6", "0.30000000000000004": "0.30000000000000004",
        ]
        for (json, text) in expected {
            XCTAssertEqual(try PHPSerializerLogic.serializeNumber(json), "d:\(text);", json)
        }
    }

    func testTopLevelScalarsAndErrors() throws {
        XCTAssertEqual(try PHPSerializerLogic.serialize("true"), "b:1;")
        XCTAssertEqual(try PHPSerializerLogic.serialize("false"), "b:0;")
        XCTAssertEqual(try PHPSerializerLogic.serialize("null"), "N;")
        XCTAssertEqual(try PHPSerializerLogic.serialize(#""hi""#), #"s:2:"hi";"#)
        XCTAssertEqual(try PHPSerializerLogic.serialize("42"), "i:42;")

        XCTAssertThrowsError(try PHPSerializerLogic.serialize("1e999")) { error in
            XCTAssertEqual(error as? PHPSerializerLogic.SerializeError, .invalidNumber("1e999"))
        }
        XCTAssertThrowsError(try PHPSerializerLogic.serializeNumber("NaN")) { error in
            XCTAssertEqual(error as? PHPSerializerLogic.SerializeError, .invalidNumber("NaN"))
        }
        XCTAssertThrowsError(try PHPSerializerLogic.serialize("{bad}")) { error in
            XCTAssertEqual(error as? JSONParseError, JSONParseError(message: "对象的键必须使用双引号字符串", line: 1, column: 2))
        }
    }

    func testInvalidClassName() throws {
        XCTAssertThrowsError(
            try PHPSerializerLogic.serialize(
                #"{"a":1}"#,
                options: .init(objectsAsStdClass: true, className: "")
            )
        ) { error in
            XCTAssertEqual(error as? PHPSerializerLogic.SerializeError, .invalidClassName(""))
        }
    }

    /// PHP 数组会把规范写法的十进制整数键转成 int；对象属性名始终是字符串。
    func testIntegerLikeKeys() throws {
        let json = #"{"1":"a","-5":"b","01":"c","-0":"d","9223372036854775808":"e"}"#
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(json),
            #"a:5:{i:1;s:1:"a";i:-5;s:1:"b";s:2:"01";s:1:"c";s:2:"-0";s:1:"d";s:19:"9223372036854775808";s:1:"e";}"#
        )
        XCTAssertEqual(
            try PHPSerializerLogic.serialize(#"{"1":2}"#, options: .init(objectsAsStdClass: true)),
            #"O:8:"stdClass":1:{s:1:"1";i:2;}"#
        )
    }

    func testDeepNestingOnSmallStack() throws {
        let json = String(repeating: "[", count: 2000) + String(repeating: "]", count: 2000)
        let expected = String(repeating: "a:1:{i:0;", count: 1999) + "a:0:{}" + String(repeating: "}", count: 1999)
        XCTAssertEqual(try onSmallStack { try PHPSerializerLogic.serialize(json) }, expected)
    }
}
