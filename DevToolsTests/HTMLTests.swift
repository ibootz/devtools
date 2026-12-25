import XCTest
@testable import DevTools

final class HTMLTests: XCTestCase {

    func testBeautifyNestedElements() throws {
        let input = "<div><p>Hello <b>world</b></p><ul><li>One</li><li>Two</li></ul></div>"
        let expected = "<div>\n" +
            "  <p>\n" +
            "    Hello\n" +
            "    <b>world</b>\n" +
            "  </p>\n" +
            "  <ul>\n" +
            "    <li>One</li>\n" +
            "    <li>Two</li>\n" +
            "  </ul>\n" +
            "</div>"
        XCTAssertEqual(try HTMLLogic.beautify(input), expected)
    }

    func testBeautifyDocumentWithDoctypeAndVoidElements() throws {
        let input = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>Test</title></head><body><br><img src=\"a.png\" alt=\"x\"/></body></html>"
        let expected = "<!DOCTYPE html>\n" +
            "<html>\n" +
            "  <head>\n" +
            "    <meta charset=\"utf-8\">\n" +
            "    <title>Test</title>\n" +
            "  </head>\n" +
            "  <body>\n" +
            "    <br>\n" +
            "    <img src=\"a.png\" alt=\"x\"/>\n" +
            "  </body>\n" +
            "</html>"
        XCTAssertEqual(try HTMLLogic.beautify(input), expected)
    }

    func testBeautifyPreservesRawElementContents() throws {
        let input = "<div><pre>  a\n    b\n</pre><script>if (a < b) {\n  x();\n}</script><style>.a{color:red}</style><textarea>  hi\n  there</textarea></div>"
        let expected = "<div>\n" +
            "  <pre>  a\n" +
            "    b\n" +
            "</pre>\n" +
            "  <script>\n" +
            "if (a < b) {\n" +
            "  x();\n" +
            "}\n" +
            "  </script>\n" +
            "  <style>.a{color:red}</style>\n" +
            "  <textarea>  hi\n" +
            "  there</textarea>\n" +
            "</div>"
        XCTAssertEqual(try HTMLLogic.beautify(input), expected)
    }

    func testBeautifyCommentAndSelfClosingTag() throws {
        XCTAssertEqual(
            try HTMLLogic.beautify("<!-- note --><div class=\"a\">x</div>"),
            "<!-- note -->\n<div class=\"a\">x</div>"
        )
        XCTAssertEqual(
            try HTMLLogic.beautify("<div><input type=\"text\" /></div>"),
            "<div>\n  <input type=\"text\" />\n</div>"
        )
    }

    func testBeautifyIndentOptions() throws {
        let input = "<div><p>a</p></div>"
        XCTAssertEqual(
            try HTMLLogic.beautify(input, options: FormatterOptions(indent: .fourSpaces)),
            "<div>\n    <p>a</p>\n</div>"
        )
        XCTAssertEqual(
            try HTMLLogic.beautify(input, options: FormatterOptions(indent: .tab)),
            "<div>\n\t<p>a</p>\n</div>"
        )
    }

    func testMinifyRemovesCommentsAndWhitespace() throws {
        let input = "<div>\n  <p>Hello <b>world</b></p>\n  <!-- c -->\n  <pre>  keep\n  me</pre>\n</div>"
        XCTAssertEqual(
            try HTMLLogic.minify(input),
            "<div><p>Hello <b>world</b></p><pre>  keep\n  me</pre></div>"
        )
    }

    func testEmptyInputThrows() {
        XCTAssertThrowsError(try HTMLLogic.beautify("  \n\t ")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
        XCTAssertThrowsError(try HTMLLogic.minify("")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
    }

    func testMalformedInputThrows() {
        XCTAssertThrowsError(try HTMLLogic.beautify("<div")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("标签未闭合（缺少 >）"))
        }
        XCTAssertThrowsError(try HTMLLogic.beautify("<script>var a = 1;")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("<script> 标签未闭合"))
        }
        XCTAssertThrowsError(try HTMLLogic.beautify("<!-- open")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("HTML/XML 注释未闭合（缺少 -->）"))
        }
    }

    /// 空元素没有闭标签，`</br>` 不对应任何一级缩进。
    func testClosingTagOfVoidElementDoesNotChangeIndent() throws {
        XCTAssertEqual(
            try HTMLLogic.beautify("<div><br></br><p>x</p></div><p>y</p>"),
            "<div>\n  <br>\n  </br>\n  <p>x</p>\n</div>\n<p>y</p>"
        )
    }

    /// 行内元素与文字之间有没有空白会影响显示。
    func testInlineTextIsNotSplitOrJoined() throws {
        XCTAssertEqual(try HTMLLogic.beautify("<p>a<b>b</b>c</p>"), "<p>\n  a<b>b</b>c\n</p>")
        XCTAssertEqual(try HTMLLogic.minify("<p><b>a</b> <i>b</i></p>"), "<p><b>a</b> <i>b</i></p>")
    }

    /// 不换行空格与全角空格不是 HTML 空白，不能折叠。
    func testNonBreakingSpacesAreContent() throws {
        XCTAssertEqual(
            try HTMLLogic.minify("<p>a\u{00A0}\u{00A0}b\u{3000}\u{3000}c</p>"),
            "<p>a\u{00A0}\u{00A0}b\u{3000}\u{3000}c</p>"
        )
    }

    /// `title` 的内容是纯文字；`<!-->` 是完整的空注释；撇号可以出现在无引号的值里。
    func testTitleAndEmptyCommentParsing() throws {
        XCTAssertEqual(try HTMLLogic.beautify("<title>List<String></title><p>a</p>"), "<title>List<String></title>\n<p>a</p>")
        XCTAssertEqual(try HTMLLogic.minify("<!--><p>a</p>"), "<p>a</p>")
        XCTAssertEqual(try HTMLLogic.minify("<a title=it's>x</a><p>it's</p>"), "<a title=it's>x</a><p>it's</p>")
    }
}
