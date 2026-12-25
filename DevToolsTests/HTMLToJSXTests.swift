import XCTest
@testable import DevTools

final class HTMLToJSXTests: XCTestCase {

    func testConvertBasicAttributesAndStyle() throws {
        let input = "<div class=\"box\" id=\"main\" style=\"color: red; font-size: 12px\">Hello</div>"
        let output = try HTMLToJSXLogic.convert(input)
        XCTAssertEqual(output, "<div className=\"box\" id=\"main\" style={{ color: \"red\", fontSize: \"12px\" }}>Hello</div>")
    }

    func testVoidAndBooleanAttributes() throws {
        let input = "<input type=\"text\" disabled readonly tabindex=\"1\">"
        let output = try HTMLToJSXLogic.convert(input)
        XCTAssertEqual(output, "<input type=\"text\" disabled readOnly tabIndex=\"1\" />")
    }

    func testNestedBlockCommentAndVoid() throws {
        let input = """
        <div class="wrapper">
          <!-- header -->
          <h1>Title</h1>
          <img src="logo.png">
        </div>
        """
        let expected = """
        <div className="wrapper">
          {/* header */}
          <h1>Title</h1>
          <img src="logo.png" />
        </div>
        """
        XCTAssertEqual(try HTMLToJSXLogic.convert(input), expected)
    }

    func testEventHandlersAndBooleanTrueValues() throws {
        let input = "<button onclick=\"handleClick()\" contenteditable=\"true\" disabled=\"disabled\">Go</button>"
        let output = try HTMLToJSXLogic.convert(input)
        XCTAssertEqual(output, "<button onClick=\"handleClick()\" contentEditable={true} disabled>Go</button>")
    }

    func testInlineMixedContentAndEscaping() throws {
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<p>Hello <b>world</b>!</p>"),
            "<p>Hello <b>world</b>!</p>"
        )
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<p>Use {x}</p>"),
            "<p>Use &#123;x&#125;</p>"
        )
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<label for=\"name\">Name</label>"),
            "<label htmlFor=\"name\">Name</label>"
        )
    }

    func testDoctypeAndMultipleRoots() throws {
        let input = "<!DOCTYPE html><div>a</div><span>b</span>"
        XCTAssertEqual(try HTMLToJSXLogic.convert(input), "<div>a</div>\n<span>b</span>")
    }

    func testUnclosedTagsAreAutoClosed() throws {
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<div><span>hi"),
            "<div>\n  <span>hi</span>\n</div>"
        )
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<MyWidget title=\"x\" />"),
            "<MyWidget title=\"x\" />"
        )
    }

    func testStyleWithURLAndCustomProperty() throws {
        let input = "<div style=\"background-image: url(data:image/png;base64,abc); --main-color: #06c; -webkit-transform: scale(1)\">x</div>"
        let expected = "<div style={{ backgroundImage: \"url(data:image/png;base64,abc)\", \"--main-color\": \"#06c\", WebkitTransform: \"scale(1)\" }}>x</div>"
        XCTAssertEqual(try HTMLToJSXLogic.convert(input), expected)
    }

    func testStyleDecodesHTMLEntities() throws {
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<div style=\"font-family: &quot;Arial&quot;; color: red\">x</div>"),
            "<div style={{ fontFamily: \"\\\"Arial\\\"\", color: \"red\" }}>x</div>"
        )
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<div style=\"content: &#39;a;b&#39;; background: url(a?x=1&amp;y=2)\">x</div>"),
            "<div style={{ content: \"'a;b'\", background: \"url(a?x=1&y=2)\" }}>x</div>"
        )
    }

    func testNonStyleAttributesKeepEntities() throws {
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<a href=\"?a=1&amp;b=2\" title=\"&quot;q&quot;\">x</a>"),
            "<a href=\"?a=1&amp;b=2\" title=\"&quot;q&quot;\">x</a>"
        )
    }

    func testIndentOption() throws {
        let output = try HTMLToJSXLogic.convert(
            "<div><p>a</p></div>",
            options: HTMLToJSXOptions(indent: "    ")
        )
        XCTAssertEqual(output, "<div>\n    <p>a</p>\n</div>")
    }

    func testEmptyInputThrows() {
        XCTAssertThrowsError(try HTMLToJSXLogic.convert("   \n\t ")) { error in
            XCTAssertEqual(error as? HTMLToJSXError, .emptyInput)
            XCTAssertNotNil(error.localizedDescription.isEmpty ? nil : error.localizedDescription)
        }
    }

    func testUnexpectedClosingTagThrows() {
        XCTAssertThrowsError(try HTMLToJSXLogic.convert("<div></span>")) { error in
            XCTAssertEqual(error as? HTMLToJSXError, .unexpectedClosingTag("span"))
        }
        XCTAssertThrowsError(try HTMLToJSXLogic.convert("</div>")) { error in
            XCTAssertEqual(error as? HTMLToJSXError, .unexpectedClosingTag("div"))
        }
    }

    func testMalformedTagThrows() {
        XCTAssertThrowsError(try HTMLToJSXLogic.convert("<div class=\"a\"")) { error in
            XCTAssertEqual(error as? HTMLToJSXError, .malformedTag(position: 0))
        }
        XCTAssertThrowsError(try HTMLToJSXLogic.convert("<div><img src=\"x\"></div")) { error in
            XCTAssertEqual(error as? HTMLToJSXError, .malformedTag(position: 18))
        }
    }

    /// JSX 文字里不能直接写 `>` 与花括号。
    func testEscapesCharactersNotAllowedInJSXText() throws {
        XCTAssertEqual(try HTMLToJSXLogic.convert("<p>a > b {c}</p>"), "<p>a &gt; b &#123;c&#125;</p>")
    }

    /// JSX 会丢掉跨行的空白，行内元素之间的空格要写成 `{" "}`。
    func testKeepsSpaceAcrossLines() throws {
        XCTAssertEqual(try HTMLToJSXLogic.convert("<p><b>a</b> <i>b</i></p>"), "<p>\n  <b>a</b>{\" \"}\n  <i>b</i>\n</p>")
        XCTAssertEqual(try HTMLToJSXLogic.convert("<p><b>a </b>b</p>"), "<p><b>a </b>b</p>")
    }

    /// `li`、`td` 等的闭标签可以省略，后一个与前一个并列（HTML 13.1.2.4）。
    func testOptionalEndTags() throws {
        XCTAssertEqual(try HTMLToJSXLogic.convert("<ul><li>a<li>b</ul>"), "<ul>\n  <li>a</li>\n  <li>b</li>\n</ul>")
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<table><tr><td>a<td>b</table>"),
            "<table>\n  <tr>\n    <td>a</td>\n    <td>b</td>\n  </tr>\n</table>"
        )
    }

    /// `</head>` 可以省略，`<body>` 不属于 `<head>`（HTML 13.1.2.4）。
    func testBodyClosesHead() throws {
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<html><head><meta charset=\"utf-8\"><body><p>a</p></body></html>"),
            "<html>\n  <head>\n    <meta charSet=\"utf-8\" />\n  </head>\n  <body>\n    <p>a</p>\n  </body>\n</html>"
        )
    }

    /// `&#149;` 在 HTML 里是 `•`（HTML 13.2.5.80）。
    func testWindows1252CharacterReferences() throws {
        XCTAssertEqual(try HTMLToJSXLogic.convert("<p>&#149; a &#x80;</p>"), "<p>• a €</p>")
        XCTAssertEqual(try HTMLToJSXLogic.convert("<p title=\"&#149;\">&#160;b</p>"), "<p title=\"•\">&#160;b</p>")
    }

    /// JSX 把大写开头的标签当成组件。
    func testUppercaseTagsAreNotComponents() throws {
        XCTAssertEqual(try HTMLToJSXLogic.convert("<DIV>a</DIV>"), "<div>a</div>")
    }

    func testPreformattedTextKeepsWhitespace() throws {
        XCTAssertEqual(try HTMLToJSXLogic.convert("<pre>a\n  b</pre>"), "<pre>{\"a\\n  b\"}</pre>")
        XCTAssertEqual(try HTMLToJSXLogic.convert("<textarea>a\n b</textarea>"), "<textarea defaultValue=\"a&#10; b\" />")
    }

    func testRawElementsUseInnerHTML() throws {
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<style>a > b { c: d }</style>"),
            "<style dangerouslySetInnerHTML={{ __html: \"a > b { c: d }\" }} />"
        )
    }

    /// React 里写了 `value` 的输入框不能编辑，初始值用 `defaultValue`。
    func testFormValuesBecomeDefaults() throws {
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<input value=\"a\"><input type=\"checkbox\" value=\"b\" checked>"),
            "<input defaultValue=\"a\" />\n<input type=\"checkbox\" value=\"b\" defaultChecked />"
        )
    }

    /// 自定义元素的属性名原样传递；`@click` 不是合法的 JSX 属性名。
    func testCustomElementsAndLibraryAttributes() throws {
        XCTAssertEqual(try HTMLToJSXLogic.convert("<my-x class=\"a\" for=\"b\">c</my-x>"), "<my-x class=\"a\" for=\"b\">c</my-x>")
        XCTAssertEqual(try HTMLToJSXLogic.convert("<a hx-get=\"/u\">b</a>"), "<a hx-get=\"/u\">b</a>")
        XCTAssertEqual(try HTMLToJSXLogic.convert("<a @click=\"f\">b</a>"), "<a {...{ \"@click\": \"f\" }}>b</a>")
    }

    func testSVGNamesRecoverCase() throws {
        XCTAssertEqual(
            try HTMLToJSXLogic.convert("<svg viewbox=\"0 0 1 1\"><lineargradient id=\"a\"></lineargradient></svg>"),
            "<svg viewBox=\"0 0 1 1\">\n  <linearGradient id=\"a\"></linearGradient>\n</svg>"
        )
    }
}
