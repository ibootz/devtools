import XCTest
@testable import DevTools

final class CSV2JSONTests: XCTestCase {

    func testBasicWithHeaderPretty() throws {
        let csv = "name,age\nAlice,30\nBob,25"
        let expected = """
        [
          {
            "name": "Alice",
            "age": "30"
          },
          {
            "name": "Bob",
            "age": "25"
          }
        ]
        """
        XCTAssertEqual(try CSV2JSONLogic.convert(csv), expected)
    }

    func testQuotedFieldsAndEmbeddedNewlines() throws {
        let csv = "a,b\r\n\"x,y\",\"he said \"\"hi\"\"\"\r\n\"line1\nline2\",z"
        let expected = #"[{"a":"x,y","b":"he said \"hi\""},{"a":"line1\nline2","b":"z"}]"#
        XCTAssertEqual(try CSV2JSONLogic.convert(csv, options: .init(prettyPrinted: false)), expected)

        // 字段内的 CRLF 原样保留
        let crlfCSV = "a,b\r\n\"x\r\ny\",2"
        XCTAssertEqual(
            try CSV2JSONLogic.convert(crlfCSV, options: .init(prettyPrinted: false)),
            #"[{"a":"x\r\ny","b":"2"}]"#
        )

        // 解析矩阵：引号字段、转义引号与字段内换行
        let rows = try CSV2JSONLogic.parse("a,b\r\n\"x,y\",\"p\"\"q\"\r\n")
        XCTAssertEqual(rows, [["a", "b"], ["x,y", "p\"q"]])
    }

    func testTypeInference() throws {
        let csv = "n,f,b,nil,s,e\n42,3.14,true,null,007,"
        XCTAssertEqual(
            try CSV2JSONLogic.convert(csv, options: .init(inferTypes: true, prettyPrinted: false)),
            #"[{"n":42,"f":3.14,"b":true,"nil":null,"s":"007","e":""}]"#
        )

        // 布尔/null 不区分大小写；严格 JSON 数字语法拒绝 +1 与 007
        let variants = "a,b,c,d,e,f,g\nTRUE,False,NULL,1.5e2,-1,+1,007"
        XCTAssertEqual(
            try CSV2JSONLogic.convert(variants, options: .init(inferTypes: true, prettyPrinted: false)),
            #"[{"a":true,"b":false,"c":null,"d":1.5e2,"e":-1,"f":"+1","g":"007"}]"#
        )

        // 不推断时全部保持原字符串
        XCTAssertEqual(
            try CSV2JSONLogic.convert("a\n42", options: .init(prettyPrinted: false)),
            #"[{"a":"42"}]"#
        )
        XCTAssertTrue(CSV2JSONLogic.isJSONNumber("1.5e2"))
        XCTAssertFalse(CSV2JSONLogic.isJSONNumber("+1"))
        XCTAssertFalse(CSV2JSONLogic.isJSONNumber(".5"))
    }

    func testDelimiterAndNoHeader() throws {
        XCTAssertEqual(
            try CSV2JSONLogic.convert("1;2\n3;4", options: .init(delimiter: ";", hasHeader: false, prettyPrinted: false)),
            #"[["1","2"],["3","4"]]"#
        )
        XCTAssertEqual(
            try CSV2JSONLogic.convert(
                "1;2\n3;4",
                options: .init(delimiter: ";", hasHeader: false, inferTypes: true, prettyPrinted: false)
            ),
            "[[1,2],[3,4]]"
        )
        XCTAssertEqual(
            try CSV2JSONLogic.convert("name|age\nAlice|30", options: .init(delimiter: "|", prettyPrinted: false)),
            #"[{"name":"Alice","age":"30"}]"#
        )
    }

    func testDuplicateAndEmptyHeaders() throws {
        let csv = "a,a,b\n1,2\n3,4,5,6"
        XCTAssertEqual(
            try CSV2JSONLogic.convert(csv, options: .init(prettyPrinted: false)),
            #"[{"a":"1","a_2":"2","b":""},{"a":"3","a_2":"4","b":"5"}]"#
        )
        XCTAssertEqual(
            try CSV2JSONLogic.convert(",b\n1,2", options: .init(prettyPrinted: false)),
            #"[{"column_1":"1","b":"2"}]"#
        )
        XCTAssertEqual(
            CSV2JSONLogic.uniqueHeaders(["a", "a", "", "b", "a_2", "a"]),
            ["a", "a_2", "column_3", "b", "a_2_2", "a_3"]
        )
    }

    func testBlankLinesAndCRLF() throws {
        XCTAssertEqual(
            try CSV2JSONLogic.convert("a,b\n\n1,2\n\n3,4\n", options: .init(prettyPrinted: false)),
            #"[{"a":"1","b":"2"},{"a":"3","b":"4"}]"#
        )
        XCTAssertEqual(try CSV2JSONLogic.convert("a,b\n", options: .init(prettyPrinted: false)), "[]")
        XCTAssertEqual(
            try CSV2JSONLogic.convert("a,b\r\n1,2\r\n", options: .init(prettyPrinted: false)),
            #"[{"a":"1","b":"2"}]"#
        )
    }

    func testMalformedInputErrors() throws {
        XCTAssertThrowsError(try CSV2JSONLogic.convert("")) { error in
            XCTAssertEqual(error as? CSV2JSONError, .emptyInput)
        }
        XCTAssertThrowsError(try CSV2JSONLogic.convert("  \n ")) { error in
            XCTAssertEqual(error as? CSV2JSONError, .emptyInput)
        }
        XCTAssertThrowsError(try CSV2JSONLogic.convert("a,b\n\"oops,2")) { error in
            XCTAssertEqual(error as? CSV2JSONError, .unterminatedQuotedField(offset: 4))
        }
        XCTAssertThrowsError(try CSV2JSONLogic.convert("a,b\n\"x\"y,2")) { error in
            XCTAssertEqual(error as? CSV2JSONError, .unexpectedCharacterAfterQuote(offset: 7))
        }
    }

    func testInvalidDelimiter() throws {
        XCTAssertThrowsError(
            try CSV2JSONLogic.convert("a,b\n1,2", options: .init(delimiter: ";,"))
        ) { error in
            XCTAssertEqual(error as? CSV2JSONError, .invalidDelimiter(";,"))
        }
        XCTAssertThrowsError(try CSV2JSONLogic.validatedDelimiter("\"")) { error in
            XCTAssertEqual(error as? CSV2JSONError, .invalidDelimiter("\""))
        }
        XCTAssertThrowsError(try CSV2JSONLogic.validatedDelimiter("\r")) { error in
            XCTAssertEqual(error as? CSV2JSONError, .invalidDelimiter("\r"))
        }
    }

    func testTypeInferenceRejectsDigitsWithCombiningMarks() throws {
        for cell in ["1\u{FE0F}\u{20E3}", "5\u{0301}", "1.5\u{20E3}"] {
            XCTAssertFalse(CSV2JSONLogic.isJSONNumber(cell))
            XCTAssertEqual(CSV2JSONLogic.cellValue(cell, inferTypes: true), .string(cell))
        }
    }

    func testErrorOffsetsCountCharacters() {
        // CRLF 算一个字符，BOM 也占一个
        for (csv, offset) in [("a,b\r\n\"oops", 4), ("\u{FEFF}a,b\n\"oops", 5), ("e\u{0301},b\n\"oops", 4)] {
            XCTAssertThrowsError(try CSV2JSONLogic.convert(csv)) { error in
                XCTAssertEqual(error as? CSV2JSONError, .unterminatedQuotedField(offset: offset))
            }
        }
        XCTAssertThrowsError(try CSV2JSONLogic.convert("a\r\n\"x\"y")) { error in
            XCTAssertEqual(error as? CSV2JSONError, .unexpectedCharacterAfterQuote(offset: 5))
        }
    }

    func testCanonicallyEquivalentHeadersAreNotDuplicates() {
        let headers = CSV2JSONLogic.uniqueHeaders(["\u{E9}", "e\u{0301}", "\u{E9}"])
        XCTAssertEqual(headers.map { Array($0.unicodeScalars) }, ["\u{E9}", "e\u{0301}", "\u{E9}_2"].map { Array($0.unicodeScalars) })
    }

    func testManyDuplicateHeadersStayLinear() {
        // 平方级实现处理这个数量需要数分钟
        let headers = CSV2JSONLogic.uniqueHeaders(Array(repeating: "a", count: 100_000))
        XCTAssertEqual(headers.last, "a_100000")
    }

    func testDelimiterMustBeSingleScalar() {
        for delimiter in ["\r\n", "e\u{0301}"] {
            XCTAssertThrowsError(try CSV2JSONLogic.validatedDelimiter(delimiter)) { error in
                XCTAssertEqual(error as? CSV2JSONError, .invalidDelimiter(delimiter))
            }
            XCTAssertThrowsError(try CSV2JSONLogic.parse("a", delimiter: Character(delimiter))) { error in
                XCTAssertEqual(error as? CSV2JSONError, .invalidDelimiter(delimiter))
            }
        }
    }
}
