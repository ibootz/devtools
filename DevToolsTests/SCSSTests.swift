import XCTest
@testable import DevTools

final class SCSSTests: XCTestCase {

    func testBeautifyVariablesAndNesting() throws {
        let input = "$primary: #333;.a{color:$primary;&:hover{color:darken($primary,10%)}}"
        let expected = "$primary: #333;\n" +
            ".a {\n" +
            "  color: $primary;\n" +
            "  &:hover {\n" +
            "    color: darken($primary, 10%);\n" +
            "  }\n" +
            "}"
        XCTAssertEqual(try SCSSLogic.beautify(input), expected)
    }

    func testBeautifyInterpolation() throws {
        XCTAssertEqual(
            try SCSSLogic.beautify(".icon-#{$name}{content:\"x\"}"),
            ".icon-#{$name} {\n  content: \"x\";\n}"
        )
    }

    func testBeautifyMixinAndComments() throws {
        let input = "// line\n$c: red;/* block */\n@mixin m($x){color:$x}\n.a{@include m($c)}"
        let expected = "// line\n" +
            "$c: red;\n" +
            "/* block */\n" +
            "@mixin m($x) {\n" +
            "  color: $x;\n" +
            "}\n" +
            ".a {\n" +
            "  @include m($c);\n" +
            "}"
        XCTAssertEqual(try SCSSLogic.beautify(input), expected)
    }

    func testBeautifyMediaQuery() throws {
        XCTAssertEqual(
            try SCSSLogic.beautify("@media screen and (max-width: 600px){.a{color:red}}"),
            "@media screen and (max-width: 600px) {\n  .a {\n    color: red;\n  }\n}"
        )
    }

    func testBeautifyIndentOptions() throws {
        XCTAssertEqual(
            try SCSSLogic.beautify(".a{color:red}", options: FormatterOptions(indent: .fourSpaces)),
            ".a {\n    color: red;\n}"
        )
        XCTAssertEqual(
            try SCSSLogic.beautify(".a{color:red}", options: FormatterOptions(indent: .tab)),
            ".a {\n\tcolor: red;\n}"
        )
    }

    func testMinify() throws {
        let input = "$primary: #333;\n.a {\n  color: $primary; // note\n  &:hover { color: blue; }\n}"
        XCTAssertEqual(
            try SCSSLogic.minify(input),
            "$primary:#333;.a{color:$primary;&:hover{color:blue}}"
        )
    }

    func testEmptyInputThrows() {
        XCTAssertThrowsError(try SCSSLogic.beautify(" \n")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
        XCTAssertThrowsError(try SCSSLogic.minify("")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
    }

    func testMalformedInputThrows() {
        XCTAssertThrowsError(try SCSSLogic.beautify(".a{color:red")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("花括号未闭合"))
        }
        XCTAssertThrowsError(try SCSSLogic.beautify(".a{color:red}}")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("多余的 }"))
        }
    }

    /// 括号里逗号后的 `//` 是注释，压缩后不能把后面的内容吞掉。
    func testLineCommentInsideParentheses() throws {
        XCTAssertEqual(try SCSSLogic.beautify("$m:(a:1,//c\n b:2);"), "$m: (a: 1, /* c */ b: 2);")
        XCTAssertEqual(try SCSSLogic.minify("$m:(a:1,//c\n b:2);"), "$m:(a:1,b:2);")
    }
}
