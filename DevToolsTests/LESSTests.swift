import XCTest
@testable import DevTools

final class LESSTests: XCTestCase {

    func testBeautifyVariablesAndFunctions() throws {
        let input = "@base: #f938ab;.box{color:@base;border:1px solid darken(@base,10%)}"
        let expected = "@base: #f938ab;\n" +
            ".box {\n" +
            "  color: @base;\n" +
            "  border: 1px solid darken(@base, 10%);\n" +
            "}"
        XCTAssertEqual(try LESSLogic.beautify(input), expected)
    }

    func testBeautifyNestedBlocksAndLineComment() throws {
        let nested = ".a{.b{color:red;&:hover{color:blue}}}"
        let expectedNested = ".a {\n" +
            "  .b {\n" +
            "    color: red;\n" +
            "    &:hover {\n" +
            "      color: blue;\n" +
            "    }\n" +
            "  }\n" +
            "}"
        XCTAssertEqual(try LESSLogic.beautify(nested), expectedNested)

        XCTAssertEqual(
            try LESSLogic.beautify("// note\n.a{color:red}"),
            "// note\n.a {\n  color: red;\n}"
        )
    }

    func testBeautifyMixin() throws {
        let input = ".mixin(@c){color:@c}\n.a{.mixin(red)}"
        let expected = ".mixin(@c) {\n" +
            "  color: @c;\n" +
            "}\n" +
            ".a {\n" +
            "  .mixin(red);\n" +
            "}"
        XCTAssertEqual(try LESSLogic.beautify(input), expected)
    }

    func testBeautifyIndentOptions() throws {
        XCTAssertEqual(
            try LESSLogic.beautify(".a{color:red}", options: FormatterOptions(indent: .fourSpaces)),
            ".a {\n    color: red;\n}"
        )
        XCTAssertEqual(
            try LESSLogic.beautify(".a{color:red}", options: FormatterOptions(indent: .tab)),
            ".a {\n\tcolor: red;\n}"
        )
    }

    func testMinify() throws {
        XCTAssertEqual(
            try LESSLogic.minify("@base: #f938ab;\n.box {\n  color: @base;\n}"),
            "@base:#f938ab;.box{color:@base}"
        )
        XCTAssertEqual(
            try LESSLogic.minify("// note\n@base: #f938ab;\n.box { color: @base; // x\n}"),
            "@base:#f938ab;.box{color:@base}"
        )
    }

    func testEmptyInputThrows() {
        XCTAssertThrowsError(try LESSLogic.beautify("")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
        XCTAssertThrowsError(try LESSLogic.minify("   ")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
    }

    func testMalformedInputThrows() {
        XCTAssertThrowsError(try LESSLogic.beautify(".a{color:red")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("花括号未闭合"))
        }
        XCTAssertThrowsError(try LESSLogic.beautify(".a{content:\"abc}")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("字符串未闭合"))
        }
    }

    /// 分离规则集赋值后的分号不能丢。
    func testDetachedRulesetKeepsSemicolon() throws {
        XCTAssertEqual(try LESSLogic.minify("@r: { color: red; };\n@a: 1;"), "@r:{color:red};@a:1;")
    }
}
