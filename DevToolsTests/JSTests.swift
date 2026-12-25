import XCTest
@testable import DevTools

final class JSTests: XCTestCase {

    func testBeautifyFunction() throws {
        let input = "function add(a,b){if(a>0){return a+b;}else{return b;} }var x=[1,2,3];"
        let expected = "function add(a, b) {\n" +
            "  if (a > 0) {\n" +
            "    return a + b;\n" +
            "  } else {\n" +
            "    return b;\n" +
            "  }\n" +
            "}\n" +
            "var x = [1, 2, 3];"
        XCTAssertEqual(try JSLogic.beautify(input), expected)
    }

    func testBeautifyStringsTemplatesAndComments() throws {
        let input = "var s=\"a;b\";var t=`x ${a+1} y`;var r=/ab+c/gi;// comment\n/* block */\nconsole.log(s);"
        let expected = "var s = \"a;b\";\n" +
            "var t = `x ${a+1} y`;\n" +
            "var r = /ab+c/gi;\n" +
            "// comment\n" +
            "/* block */ console.log(s);"
        XCTAssertEqual(try JSLogic.beautify(input), expected)
    }

    func testBeautifyRegexAndDivision() throws {
        let input = "var re = /a\\/b/gi; var x = a / b / c; function f(){ return /x/.test(s); }"
        let expected = "var re = /a\\/b/gi;\n" +
            "var x = a / b / c;\n" +
            "function f() {\n" +
            "  return /x/.test(s);\n" +
            "}"
        XCTAssertEqual(try JSLogic.beautify(input), expected)
    }

    func testBeautifyControlStructures() throws {
        XCTAssertEqual(
            try JSLogic.beautify("const f = (x) => x * 2; const o = {a: 1, b: [2, 3]};"),
            "const f = (x) => x * 2;\nconst o = {\n  a: 1, b: [2, 3]\n};"
        )
        XCTAssertEqual(
            try JSLogic.beautify("for (let i = 0; i < 10; i++) { console.log(i); }"),
            "for (let i = 0; i < 10; i++) {\n  console.log(i);\n}"
        )
        XCTAssertEqual(try JSLogic.beautify("var x = a ? b : c;"), "var x = a ? b : c;")
    }

    func testBeautifyIndentOptions() throws {
        let input = "function f(){return 1;}"
        XCTAssertEqual(
            try JSLogic.beautify(input, options: FormatterOptions(indent: .fourSpaces)),
            "function f() {\n    return 1;\n}"
        )
        XCTAssertEqual(
            try JSLogic.beautify(input, options: FormatterOptions(indent: .tab)),
            "function f() {\n\treturn 1;\n}"
        )
    }

    func testMinifyDropsComments() throws {
        XCTAssertEqual(
            try JSLogic.minify("function f() { // c\n /* b */ return 1; }"),
            "function f(){return 1;}"
        )
    }

    func testMinifyPreservesASI() throws {
        XCTAssertEqual(
            try JSLogic.minify("function f(){let a=1\nlet b=2\nreturn a+b\n}"),
            "function f(){let a=1\nlet b=2\nreturn a+b}"
        )
        XCTAssertEqual(
            try JSLogic.minify("function f(){return\n1}"),
            "function f(){return\n1}"
        )
    }

    func testMinifySpacingAndRegex() throws {
        XCTAssertEqual(
            try JSLogic.minify("var r = /a b/g; var x = a / b;"),
            "var r=/a b/g;var x=a/b;"
        )
    }

    func testEmptyInputThrows() {
        XCTAssertThrowsError(try JSLogic.beautify("  ")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
        XCTAssertThrowsError(try JSLogic.minify("\n")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
    }

    func testMalformedInputThrows() {
        XCTAssertThrowsError(try JSLogic.beautify("var s = \"abc")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("字符串未闭合"))
        }
        XCTAssertThrowsError(try JSLogic.beautify("/* abc")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("块注释未闭合（缺少 */）"))
        }
        XCTAssertThrowsError(try JSLogic.beautify("function f() { return (1]; }")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("括号不匹配：期望 )，实际 ]"))
        }
        XCTAssertThrowsError(try JSLogic.minify("function f() { return 1;")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("括号未闭合：缺少 }"))
        }
    }
}
