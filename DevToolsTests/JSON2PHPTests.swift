import XCTest
@testable import DevTools

final class JSON2PHPTests: XCTestCase {

    func testShortArrayPretty() throws {
        let json = #"{"name":"Alice","age":30,"tags":["a","b"]}"#
        let expected = """
        [
            'name' => 'Alice',
            'age' => 30,
            'tags' => [
                'a',
                'b'
            ]
        ]
        """
        XCTAssertEqual(try JSON2PHPLogic.convert(json), expected)
    }

    func testLongArraySyntax() throws {
        let json = #"{"name":"Alice","tags":["a","b"]}"#
        let expected = """
        array(
            'name' => 'Alice',
            'tags' => array(
                'a',
                'b'
            )
        )
        """
        XCTAssertEqual(try JSON2PHPLogic.convert(json, options: .init(useShortArray: false)), expected)

        XCTAssertEqual(try JSON2PHPLogic.convert("{}", options: .init(useShortArray: false, prettyPrinted: false)), "array()")
        XCTAssertEqual(try JSON2PHPLogic.convert("[]", options: .init(useShortArray: false)), "array()")
        XCTAssertEqual(try JSON2PHPLogic.convert("[]", options: .init(prettyPrinted: false)), "[]")
    }

    func testSingleQuoteEscaping() throws {
        XCTAssertEqual(JSON2PHPLogic.singleQuoted("it's"), #"'it\'s'"#)
        XCTAssertEqual(JSON2PHPLogic.singleQuoted(#"C:\tmp"#), #"'C:\\tmp'"#)
        XCTAssertEqual(JSON2PHPLogic.singleQuoted("plain"), "'plain'")

        let json = #"{"quote":"it's","path":"C:\\tmp","mix":"a\\'b"}"#
        XCTAssertEqual(
            try JSON2PHPLogic.convert(json, options: .init(prettyPrinted: false)),
            #"['quote' => 'it\'s', 'path' => 'C:\\tmp', 'mix' => 'a\\\'b']"#
        )
        // 对象键同样走单引号转义
        XCTAssertEqual(
            try JSON2PHPLogic.convert(#"{"a'b":"x"}"#, options: .init(prettyPrinted: false)),
            #"['a\'b' => 'x']"#
        )
    }

    func testScalarsAndEmptyContainers() throws {
        let json = #"{"bool":true,"nil":null,"num":1.5,"arr":[],"obj":{}}"#
        XCTAssertEqual(
            try JSON2PHPLogic.convert(json, options: .init(prettyPrinted: false)),
            "['bool' => true, 'nil' => null, 'num' => 1.5, 'arr' => [], 'obj' => []]"
        )
        XCTAssertEqual(try JSON2PHPLogic.convert(#""hello""#), "'hello'")
        XCTAssertEqual(try JSON2PHPLogic.convert("null"), "null")
        XCTAssertEqual(try JSON2PHPLogic.convert("true"), "true")
        XCTAssertEqual(try JSON2PHPLogic.convert("42"), "42")
    }

    func testTopLevelArrayAndCompactOutput() throws {
        let expected = """
        [
            1,
            2,
            3
        ]
        """
        XCTAssertEqual(try JSON2PHPLogic.convert("[1,2,3]"), expected)
        XCTAssertEqual(
            try JSON2PHPLogic.convert(#"{"a":{"b":[1,2]}}"#, options: .init(prettyPrinted: false)),
            "['a' => ['b' => [1, 2]]]"
        )
    }

    func testInvalidJSONThrows() throws {
        XCTAssertThrowsError(try JSON2PHPLogic.convert("{bad}")) { error in
            XCTAssertTrue(error is OrderedJSONError)
        }
        XCTAssertThrowsError(try JSON2PHPLogic.convert("")) { error in
            XCTAssertEqual(error as? OrderedJSONError, .emptyInput)
        }
    }
}
