import XCTest
@testable import DevTools

final class MarkdownPreviewTests: XCTestCase {
    func testHeadings() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("# Title"), "<h1>Title</h1>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("## 二级标题"), "<h2>二级标题</h2>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("##### Bad"), "<h5>Bad</h5>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("###### H6"), "<h6>H6</h6>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("# Not closed ###"), "<h1>Not closed</h1>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("#hashtag"), "<p>#hashtag</p>")
    }

    func testInlineFormatting() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("**bold**"), "<p><strong>bold</strong></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("__bold__"), "<p><strong>bold</strong></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("*italic*"), "<p><em>italic</em></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("_italic_"), "<p><em>italic</em></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("`let x = 1 < 2`"), "<p><code>let x = 1 &lt; 2</code></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("***both***"), "<p><strong><em>both</em></strong></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("**bold *italic***"), "<p><strong>bold <em>italic</em></strong></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("*italic **bold***"), "<p><em>italic <strong>bold</strong></em></p>")
    }

    func testFencedCodeBlock() {
        let markdown = "```swift\nlet x = 1 < 2\nprint(\"hi\")\n```"
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML(markdown),
            "<pre><code class=\"language-swift\">let x = 1 &lt; 2\nprint(\"hi\")</code></pre>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("```\nline1\nline2\n```"),
            "<pre><code>line1\nline2</code></pre>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("```\nlet a = 1"),
            "<pre><code>let a = 1</code></pre>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("~~~js\nvar a = 1;\n~~~"),
            "<pre><code class=\"language-js\">var a = 1;</code></pre>"
        )
    }

    func testBlockquoteAndHorizontalRule() {
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("> quote\n\n---"),
            "<blockquote><p>quote</p></blockquote>\n<hr>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("> line1\n> line2"),
            "<blockquote><p>line1\nline2</p></blockquote>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("> outer\n> > inner"),
            "<blockquote><p>outer</p>\n<blockquote><p>inner</p></blockquote></blockquote>"
        )
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("a\n\n***\n\nb"), "<p>a</p>\n<hr>\n<p>b</p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("___"), "<hr>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("- - -"), "<hr>")
    }

    func testUnorderedListWithNesting() {
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("- a\n  - b\n    - c\n- d"),
            "<ul><li>a<ul><li>b<ul><li>c</li></ul></li></ul></li><li>d</li></ul>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("* one\n* two"),
            "<ul><li>one</li><li>two</li></ul>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("+ plus"),
            "<ul><li>plus</li></ul>"
        )
    }

    func testOrderedListWithNesting() {
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("1. one\n   - sub\n2. two"),
            "<ol><li>one<ul><li>sub</li></ul></li><li>two</li></ol>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("1. first\n2. second"),
            "<ol><li>first</li><li>second</li></ol>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("3. third\n4. fourth"),
            "<ol start=\"3\"><li>third</li><li>fourth</li></ol>"
        )
    }

    func testLinksImagesAndAutolinks() {
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("[Example](https://example.com)"),
            "<p><a href=\"https://example.com\">Example</a></p>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("[Docs](https://example.com/docs \"文档\")"),
            "<p><a href=\"https://example.com/docs\" title=\"文档\">Docs</a></p>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("![Logo](https://example.com/logo.png \"标题\")"),
            "<p><img src=\"https://example.com/logo.png\" alt=\"Logo\" title=\"标题\"></p>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("<https://example.com>"),
            "<p><a href=\"https://example.com\">https://example.com</a></p>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("<user@example.com>"),
            "<p><a href=\"mailto:user@example.com\">user@example.com</a></p>"
        )
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("Visit https://example.com today."),
            "<p>Visit <a href=\"https://example.com\">https://example.com</a> today.</p>"
        )
    }

    func testEscapesAndHTMLEscaping() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("\\*not italic\\*"), "<p>*not italic*</p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("\\# not heading"), "<p># not heading</p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("\\[not link\\](target)"), "<p>[not link](target)</p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("5 < 6 & 7 > 4"), "<p>5 &lt; 6 &amp; 7 &gt; 4</p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("snake_case_name"), "<p>snake_case_name</p>")
    }

    func testParagraphsAndEmptyInput() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML(""), "")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("\n\n  \n"), "")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("line one\nline two"), "<p>line one\nline two</p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("a\n\nb"), "<p>a</p>\n<p>b</p>")
    }

    func testHTMLDocument() {
        let markdown = "# Title\n\nHello **world**"
        let document = MarkdownPreviewLogic.toHTMLDocument(markdown)
        XCTAssertTrue(document.hasPrefix("<!DOCTYPE html>"))
        XCTAssertTrue(document.contains("<meta charset=\"utf-8\">"))
        XCTAssertTrue(document.contains("<title>Markdown Preview</title>"))
        XCTAssertTrue(document.contains("<style>"))
        XCTAssertTrue(document.contains(MarkdownPreviewLogic.baseCSS))
        XCTAssertTrue(document.contains("<h1>Title</h1>"))
        XCTAssertTrue(document.contains("<p>Hello <strong>world</strong></p>"))
        XCTAssertTrue(document.hasSuffix("</html>"))

        let custom = MarkdownPreviewLogic.toHTMLDocument("", title: "自定义 <标题>")
        XCTAssertTrue(custom.contains("<title>自定义 &lt;标题&gt;</title>"))
    }

    /// 点击后能在预览页执行脚本的地址不输出，文字保留。
    func testScriptURLsAreNotLinked() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("[a](javascript:alert(1))"), "<p><a>a</a></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("[a](JAVA&#10;SCRIPT:x)"), "<p><a>a</a></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("[a](data:text/html,x)"), "<p><a>a</a></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("![a](javascript:x)"), "<p><img src=\"\" alt=\"a\"></p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("<javascript:x>"), "<p><a>javascript:x</a></p>")
    }

    /// 列表项的首行也可以是标题、代码块、引用（CommonMark 5.2）。
    func testBlocksInsideListItems() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("- # a"), "<ul><li><h1>a</h1></li></ul>")
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("- ```\n  x\n\n  y\n  ```"),
            "<ul><li><pre><code>x\n\ny</code></pre></li></ul>"
        )
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("- > a"), "<ul><li><blockquote><p>a</p></blockquote></li></ul>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("1. - a"), "<ol><li><ul><li>a</li></ul></li></ol>")
    }

    /// 列表项之间有空行时每段带 `<p>`（CommonMark 5.3）。
    func testLooseAndTightLists() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("- a\n\n- b"), "<ul><li><p>a</p></li><li><p>b</p></li></ul>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("- a\n\n  b"), "<ul><li><p>a</p>\n<p>b</p></li></ul>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("- a\n  b"), "<ul><li>a\nb</li></ul>")
    }

    /// 段落的后续行可以省略 `>`（CommonMark 5.1）。
    func testLazyContinuation() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("> a\nb"), "<blockquote><p>a\nb</p></blockquote>")
    }

    func testSetextHeadingsAndIndentedCode() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("a\n==="), "<h1>a</h1>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("a\n---"), "<h2>a</h2>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("    a <b>\n\n    c"), "<pre><code>a &lt;b&gt;\n\nc</code></pre>")
    }

    func testReferenceLinks() {
        XCTAssertEqual(
            MarkdownPreviewLogic.toHTML("[a][B] [b]\n\n[b]: /u \"t\""),
            "<p><a href=\"/u\" title=\"t\">a</a> <a href=\"/u\" title=\"t\">b</a></p>"
        )
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("[a]: /u\n---"), "<hr>")
    }

    func testHardLineBreaks() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("a  \nb"), "<p>a<br>\nb</p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("a\\\nb"), "<p>a<br>\nb</p>")
    }

    /// 实体不二次转义；地址里的反斜杠转义要还原。
    func testEntitiesAndEscapesInLinks() {
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("&copy; &amp; &x"), "<p>&copy; &amp; &amp;x</p>")
        XCTAssertEqual(MarkdownPreviewLogic.toHTML("[a](b\\)c)"), "<p><a href=\"b)c\">a</a></p>")
    }
}
