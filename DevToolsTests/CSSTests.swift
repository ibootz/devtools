import XCTest
@testable import DevTools

final class CSSTests: XCTestCase {

    func testBeautifyRules() throws {
        let input = "body{margin:0;padding:0;color:#333}.a,.b{font-size:12px;background:url(\"x.png\") no-repeat}"
        let expected = "body {\n" +
            "  margin: 0;\n" +
            "  padding: 0;\n" +
            "  color: #333;\n" +
            "}\n" +
            ".a, .b {\n" +
            "  font-size: 12px;\n" +
            "  background: url(\"x.png\") no-repeat;\n" +
            "}"
        XCTAssertEqual(try CSSLogic.beautify(input), expected)
    }

    func testBeautifyMediaAndPseudoSelectors() throws {
        XCTAssertEqual(
            try CSSLogic.beautify("@media (max-width: 600px){.a{color:red}}"),
            "@media (max-width: 600px) {\n  .a {\n    color: red;\n  }\n}"
        )
        let input = "a:hover,a::before{color:red!important}input[type=\"text\"]{border:1px solid #ccc}"
        let expected = "a:hover, a::before {\n" +
            "  color: red !important;\n" +
            "}\n" +
            "input[type=\"text\"] {\n" +
            "  border: 1px solid #ccc;\n" +
            "}"
        XCTAssertEqual(try CSSLogic.beautify(input), expected)
    }

    func testBeautifyComments() throws {
        let input = "/* head */\n.a{/* inline */color:red}"
        let expected = "/* head */\n" +
            ".a {\n" +
            "  /* inline */\n" +
            "  color: red;\n" +
            "}"
        XCTAssertEqual(try CSSLogic.beautify(input), expected)
    }

    func testBeautifyAtRulesAndVariables() throws {
        let keyframes = "@import url(\"a.css\");\n@keyframes spin{from{transform:rotate(0)}to{transform:rotate(360deg)}}"
        let expectedKeyframes = "@import url(\"a.css\");\n" +
            "@keyframes spin {\n" +
            "  from {\n" +
            "    transform: rotate(0);\n" +
            "  }\n" +
            "  to {\n" +
            "    transform: rotate(360deg);\n" +
            "  }\n" +
            "}"
        XCTAssertEqual(try CSSLogic.beautify(keyframes), expectedKeyframes)

        let variables = ":root{--color:#fff}.a{color:var(--color)}"
        let expectedVariables = ":root {\n" +
            "  --color: #fff;\n" +
            "}\n" +
            ".a {\n" +
            "  color: var(--color);\n" +
            "}"
        XCTAssertEqual(try CSSLogic.beautify(variables), expectedVariables)
    }

    func testBeautifyIndentOptions() throws {
        XCTAssertEqual(
            try CSSLogic.beautify(".a{color:red}", options: FormatterOptions(indent: .fourSpaces)),
            ".a {\n    color: red;\n}"
        )
        XCTAssertEqual(
            try CSSLogic.beautify(".a{color:red}", options: FormatterOptions(indent: .tab)),
            ".a {\n\tcolor: red;\n}"
        )
    }

    func testMinify() throws {
        XCTAssertEqual(
            try CSSLogic.minify("body { margin: 0; padding: 0; } .a { color: red; }"),
            "body{margin:0;padding:0}.a{color:red}"
        )
        XCTAssertEqual(
            try CSSLogic.minify("@media (min-width: 600px) { .a { color: red; } }"),
            "@media (min-width:600px){.a{color:red}}"
        )
    }

    func testEmptyInputThrows() {
        XCTAssertThrowsError(try CSSLogic.beautify(" ")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
        XCTAssertThrowsError(try CSSLogic.minify("\n")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
    }

    func testMalformedInputThrows() {
        XCTAssertThrowsError(try CSSLogic.beautify(".a{color:red")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("花括号未闭合"))
        }
        XCTAssertThrowsError(try CSSLogic.beautify(".a{color:red}}")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("多余的 }"))
        }
        XCTAssertThrowsError(try CSSLogic.beautify(".a{content:\"abc}")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("字符串未闭合"))
        }
    }

    /// 自定义属性的值可以是 `{…}`，后面的分号不能丢。
    func testCustomPropertyBlocksKeepSemicolons() throws {
        XCTAssertEqual(try CSSLogic.minify(":root{--x:{a:b};--y:1}"), ":root{--x:{a:b};--y:1}")
    }

    /// 无引号 url 里的撇号是地址的一部分。
    func testUnquotedURLIsKeptVerbatim() throws {
        XCTAssertEqual(try CSSLogic.minify("a{background:url(it's.png)}"), "a{background:url(it's.png)}")
    }

    /// `/*! … */` 是要求保留的许可声明。
    func testMinifyKeepsLicenseComments() throws {
        XCTAssertEqual(try CSSLogic.minify("/*! MIT */\n/* x */ a { b: c; }"), "/*! MIT */a{b:c}")
    }
}
