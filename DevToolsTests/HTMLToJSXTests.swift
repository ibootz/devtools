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
}
