import XCTest
@testable import DevTools

final class XMLTests: XCTestCase {

    func testBeautifyDocument() throws {
        let input = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><root><item id=\"1\">One</item><item id=\"2\"><name>A</name><name>B</name></item></root>"
        let expected = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" +
            "<root>\n" +
            "  <item id=\"1\">One</item>\n" +
            "  <item id=\"2\">\n" +
            "    <name>A</name>\n" +
            "    <name>B</name>\n" +
            "  </item>\n" +
            "</root>"
        XCTAssertEqual(try XMLLogic.beautify(input), expected)
    }

    func testBeautifyDoctypeCdataAndComment() throws {
        XCTAssertEqual(
            try XMLLogic.beautify("<!DOCTYPE note [<!ELEMENT note (to)>]><note><to>Tove</to></note>"),
            "<!DOCTYPE note [<!ELEMENT note (to)>]>\n<note>\n  <to>Tove</to>\n</note>"
        )
        XCTAssertEqual(
            try XMLLogic.beautify("<root><![CDATA[<a>&b]]></root>"),
            "<root><![CDATA[<a>&b]]></root>"
        )
        XCTAssertEqual(
            try XMLLogic.beautify("<!-- c --><root><a/></root>"),
            "<!-- c -->\n<root>\n  <a/>\n</root>"
        )
    }

    func testBeautifyAttributesAndCaseSensitivity() throws {
        XCTAssertEqual(
            try XMLLogic.beautify("<a href=\"x\" data-id='1' disabled><b/></a>"),
            "<a href=\"x\" data-id='1' disabled>\n  <b/>\n</a>"
        )
        XCTAssertEqual(
            try XMLLogic.beautify("<Root><Child>x</Child></Root>"),
            "<Root>\n  <Child>x</Child>\n</Root>"
        )
    }

    func testBeautifyInlineEmptyAndTextElements() throws {
        XCTAssertEqual(
            try XMLLogic.beautify("<root><a></a><b>text</b></root>"),
            "<root>\n  <a></a>\n  <b>text</b>\n</root>"
        )
    }

    func testHTMLVoidElementNamesAreOrdinaryElements() throws {
        XCTAssertEqual(
            try XMLLogic.beautify("<root><link><a>x</a></link><br>y</br></root>"),
            "<root>\n  <link>\n    <a>x</a>\n  </link>\n  <br>y</br>\n</root>"
        )
        XCTAssertThrowsError(try XMLLogic.beautify("<root><br></root>")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("标签不匹配：期望 </br>，实际 </root>"))
        }
    }

    func testBeautifyIndentOptions() throws {
        let input = "<root><a>x</a></root>"
        XCTAssertEqual(
            try XMLLogic.beautify(input, options: FormatterOptions(indent: .fourSpaces)),
            "<root>\n    <a>x</a>\n</root>"
        )
        XCTAssertEqual(
            try XMLLogic.beautify(input, options: FormatterOptions(indent: .tab)),
            "<root>\n\t<a>x</a>\n</root>"
        )
    }

    func testMinifyRemovesWhitespaceAndComments() throws {
        XCTAssertEqual(
            try XMLLogic.minify("  <root>\n  <a> x </a>\n</root>"),
            "<root><a>x</a></root>"
        )
        XCTAssertEqual(
            try XMLLogic.minify("<!-- c --><root><a> x </a></root>"),
            "<root><a>x</a></root>"
        )
    }

    func testEmptyInputThrows() {
        XCTAssertThrowsError(try XMLLogic.beautify("   ")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
        XCTAssertThrowsError(try XMLLogic.minify("")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
    }

    func testMalformedInputThrows() {
        XCTAssertThrowsError(try XMLLogic.beautify("<a><b></a></b>")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("标签不匹配：期望 </b>，实际 </a>"))
        }
        XCTAssertThrowsError(try XMLLogic.beautify("<a><b></b>")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("标签未闭合：<a>"))
        }
        XCTAssertThrowsError(try XMLLogic.beautify("</a>")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("多余的结束标签 </a>"))
        }
    }

    /// 文字与子元素混排时，空白是内容（XML 1.0 2.10）。
    func testMixedContentKeepsWhitespace() throws {
        XCTAssertEqual(try XMLLogic.beautify("<p>a<b>b</b>c</p>"), "<p>a<b>b</b>c</p>")
        XCTAssertEqual(try XMLLogic.beautify("<p>a <b>b</b> c</p>"), "<p>a <b>b</b> c</p>")
        XCTAssertEqual(try XMLLogic.minify("<p><b>a</b> and <i>b</i></p>"), "<p><b>a</b> and <i>b</i></p>")
    }

    /// `xml:space="preserve"` 要求空白原样保留（XML 1.0 2.10）。
    func testPreserveSpaceAttribute() throws {
        XCTAssertEqual(try XMLLogic.minify("<a xml:space=\"preserve\">  x\n  y </a>"), "<a xml:space=\"preserve\">  x\n  y </a>")
        XCTAssertEqual(
            try XMLLogic.beautify("<a xml:space=\"preserve\">  x\n  y </a>"),
            "<a xml:space=\"preserve\">  x\n  y </a>"
        )
    }

    /// 内部子集注释里的撇号与 `>` 不影响声明的结束位置。
    func testDoctypeSubsetWithCommentAndQuotes() throws {
        XCTAssertEqual(
            try XMLLogic.minify("<!DOCTYPE a [<!-- it's > ] --><!ELEMENT a ANY>]><a/>"),
            "<!DOCTYPE a [<!-- it's > ] --><!ELEMENT a ANY>]><a/>"
        )
    }
}
