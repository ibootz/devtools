import XCTest
@testable import DevTools

final class JSON2CSVTests: XCTestCase {

    func testBasicObjectArray() throws {
        let json = #"[{"name":"Alice","age":30},{"name":"Bob","age":25}]"#
        XCTAssertEqual(try JSON2CSVLogic.convert(json), "name,age\nAlice,30\nBob,25")
    }

    func testUnionHeadersAndMissingCells() throws {
        let json = #"[{"a":1,"b":2},{"b":3,"c":4},{"a":5}]"#
        XCTAssertEqual(try JSON2CSVLogic.convert(json), "a,b,c\n1,2,\n,3,4\n5,,")

        // 列顺序按首次出现顺序，缺失的键输出空单元格
        let value = try JSONDocument.parse(json, duplicateKeys: .lastWins)
        let table = try JSON2CSVLogic.makeTable(from: value)
        XCTAssertEqual(table.headers, ["a", "b", "c"])
        XCTAssertEqual(table.rows, [["1", "2", ""], ["", "3", "4"], ["5", "", ""]])
    }

    func testRFC4180Quoting() throws {
        let json = #"[{"text":"a,b","quote":"say \"hi\"","line":"x\ny","plain":"ok"}]"#
        let expected = "text,quote,line,plain\n\"a,b\",\"say \"\"hi\"\"\",\"x\ny\",ok"
        XCTAssertEqual(try JSON2CSVLogic.convert(json), expected)

        XCTAssertEqual(JSON2CSVLogic.escapeField("a,b", delimiter: ","), "\"a,b\"")
        XCTAssertEqual(JSON2CSVLogic.escapeField("say \"hi\"", delimiter: ","), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(JSON2CSVLogic.escapeField("x\ny", delimiter: ","), "\"x\ny\"")
        XCTAssertEqual(JSON2CSVLogic.escapeField("plain", delimiter: ","), "plain")
    }

    func testNestedValuesAsCompactJSON() throws {
        let json = #"[{"id":1,"tags":["a","b"],"meta":{"k":"v","n":2}}]"#
        let expected = "id,tags,meta\n1,\"[\"\"a\"\",\"\"b\"\"]\",\"{\"\"k\"\":\"\"v\"\",\"\"n\"\":2}\""
        XCTAssertEqual(try JSON2CSVLogic.convert(json), expected)

        // null 输出空单元格，布尔输出 true/false
        let special = #"[{"x":null,"y":true,"z":false}]"#
        XCTAssertEqual(try JSON2CSVLogic.convert(special), "x,y,z\n,true,false")
    }

    func testDelimiterAndHeaderOptions() throws {
        let json = #"[{"name":"Alice","age":30},{"name":"Bob","age":25}]"#
        let options = JSON2CSVLogic.Options(delimiter: ";", includeHeader: false)
        XCTAssertEqual(try JSON2CSVLogic.convert(json, options: options), "Alice;30\nBob;25")
        XCTAssertEqual(try JSON2CSVLogic.convert(json, delimiter: "|"), "name|age\nAlice|30\nBob|25")
        XCTAssertEqual(
            try JSON2CSVLogic.convert(#"[{"a":1},{"a":2}]"#, options: .init(lineEnding: "\r\n")),
            "a\r\n1\r\n2"
        )
    }

    func testSingleObjectAndArrayOfArrays() throws {
        XCTAssertEqual(try JSON2CSVLogic.convert(#"{"a":1,"b":"x"}"#), "a,b\n1,x")
        XCTAssertEqual(try JSON2CSVLogic.convert("[[1,2],[3,4]]"), "1,2\n3,4")
    }

    func testEmptyArrayAndInvalidStructure() throws {
        XCTAssertEqual(try JSON2CSVLogic.convert("[]"), "")

        XCTAssertThrowsError(try JSON2CSVLogic.convert("42")) { error in
            XCTAssertEqual(
                error as? JSON2CSVError,
                .unsupportedStructure("JSON 顶层必须是由对象组成的数组（或单个对象）")
            )
        }
        XCTAssertThrowsError(try JSON2CSVLogic.convert(#"[{"a":1},2]"#)) { error in
            XCTAssertEqual(
                error as? JSON2CSVError,
                .unsupportedStructure("JSON 数组元素必须全部是对象或全部是数组")
            )
        }
        XCTAssertThrowsError(try JSON2CSVLogic.convert("{bad}")) { error in
            XCTAssertEqual(error as? JSONParseError, JSONParseError(message: "对象的键必须使用双引号字符串", line: 1, column: 2))
        }
    }

    func testInvalidDelimiter() throws {
        XCTAssertThrowsError(
            try JSON2CSVLogic.convert(#"[{"a":1}]"#, options: .init(delimiter: ";;"))
        ) { error in
            XCTAssertEqual(error as? JSON2CSVError, .invalidDelimiter(";;"))
        }
        XCTAssertThrowsError(try JSON2CSVLogic.validatedDelimiter("\"")) { error in
            XCTAssertEqual(error as? JSON2CSVError, .invalidDelimiter("\""))
        }
        XCTAssertThrowsError(try JSON2CSVLogic.convert(#"[{"a":1}]"#, options: .init(delimiter: "\n"))) { error in
            XCTAssertEqual(error as? JSON2CSVError, .invalidDelimiter("\n"))
        }
    }

    func testQuotesFieldsBySourceScalars() throws {
        // CRLF 是单个 Character；引号、分隔符会与其后的组合字符并成一个 Character
        XCTAssertEqual(try JSON2CSVLogic.convert(#"[{"a":"x\r\ny","b":1}]"#), "a,b\n\"x\r\ny\",1")
        for (field, expected) in [
            ("q\"\u{0301}", "\"q\"\"\u{0301}\""),
            ("a,\u{0301}b", "\"a,\u{0301}b\""),
            ("a\n\u{0301}", "\"a\n\u{0301}\""),
        ] {
            XCTAssertEqual(
                Array(JSON2CSVLogic.escapeField(field, delimiter: ",").unicodeScalars),
                Array(expected.unicodeScalars)
            )
        }
    }

    func testSingleEmptyFieldRowSurvivesRoundTrip() throws {
        let csv = try JSON2CSVLogic.convert(#"[{"a":null},{"a":"x"},{"a":""}]"#)
        XCTAssertEqual(csv, "a\n\"\"\nx\n\"\"")
        XCTAssertEqual(
            try CSV2JSONLogic.convert(csv, options: .init(prettyPrinted: false)),
            #"[{"a":""},{"a":"x"},{"a":""}]"#
        )
    }

    func testCanonicallyEquivalentKeysStaySeparateColumns() throws {
        let csv = try JSON2CSVLogic.convert("[{\"\u{E9}\":1,\"e\u{0301}\":2}]")
        XCTAssertEqual(Array(csv.unicodeScalars), Array("\u{E9},e\u{0301}\n1,2".unicodeScalars))
    }

    func testDelimiterMustBeSingleScalar() {
        for delimiter in ["\r\n", "e\u{0301}", ""] {
            XCTAssertThrowsError(try JSON2CSVLogic.validatedDelimiter(delimiter)) { error in
                XCTAssertEqual(error as? JSON2CSVError, .invalidDelimiter(delimiter))
            }
        }
    }

    func testSparseTableBeyondLimitIsRejected() {
        let json = "[" + (0..<4000).map { "{\"k\($0)\":1}" }.joined(separator: ",") + "]"
        XCTAssertThrowsError(try JSON2CSVLogic.convert(json)) { error in
            XCTAssertTrue(error.localizedDescription.contains("4000 行 × 4000 列"), error.localizedDescription)
        }
    }
}
