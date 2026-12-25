import XCTest
@testable import DevTools

final class ERBTests: XCTestCase {

    func testBeautifyEachBlock() throws {
        let input = "<ul><% items.each do |item| %><li><%= item.name %></li><% end %></ul>"
        let expected = "<ul>\n" +
            "  <% items.each do |item| %>\n" +
            "    <li><%= item.name %></li>\n" +
            "  <% end %>\n" +
            "</ul>"
        XCTAssertEqual(try ERBLogic.beautify(input), expected)
    }

    func testBeautifyIfElseBlock() throws {
        let input = "<% if user %><p>Hello <%= user.name %></p><% else %><p>Guest</p><% end %>"
        let expected = "<% if user %>\n" +
            "  <p>Hello <%= user.name %></p>\n" +
            "<% else %>\n" +
            "  <p>Guest</p>\n" +
            "<% end %>"
        XCTAssertEqual(try ERBLogic.beautify(input), expected)
    }

    func testBeautifyInlineAndComment() throws {
        XCTAssertEqual(
            try ERBLogic.beautify("<p>Hello <%= name %></p>"),
            "<p>Hello <%= name %></p>"
        )
        XCTAssertEqual(
            try ERBLogic.beautify("<%# note %><div><%= title %></div>"),
            "<%# note %>\n<div><%= title %></div>"
        )
    }

    func testBeautifyIndentOptions() throws {
        let input = "<ul><% items.each do |item| %><li><%= item %></li><% end %></ul>"
        XCTAssertEqual(
            try ERBLogic.beautify(input, options: FormatterOptions(indent: .fourSpaces)),
            "<ul>\n    <% items.each do |item| %>\n        <li><%= item %></li>\n    <% end %>\n</ul>"
        )
        XCTAssertEqual(
            try ERBLogic.beautify(input, options: FormatterOptions(indent: .tab)),
            "<ul>\n\t<% items.each do |item| %>\n\t\t<li><%= item %></li>\n\t<% end %>\n</ul>"
        )
    }

    func testBeautifyVoidElementsDoNotIndentFollowingContent() throws {
        XCTAssertEqual(
            try ERBLogic.beautify("<div><br><p>a</p></div>"),
            "<div>\n  <br>\n  <p>a</p>\n</div>"
        )
        XCTAssertEqual(
            try ERBLogic.beautify("<div><img src=\"<%= url %>\" alt=\"x\"><p>a</p></div>"),
            "<div>\n  <img src=\"<%= url %>\" alt=\"x\">\n  <p>a</p>\n</div>"
        )
    }

    func testBeautifyVoidElementsInsideBlock() throws {
        let input = "<ul><% items.each do |item| %><li><%= item %><br><INPUT name=\"q\"></li><hr><% end %></ul><p>z</p>"
        let expected = "<ul>\n" +
            "  <% items.each do |item| %>\n" +
            "    <li>\n" +
            "      <%= item %>\n" +
            "      <br>\n" +
            "      <INPUT name=\"q\">\n" +
            "    </li>\n" +
            "    <hr>\n" +
            "  <% end %>\n" +
            "</ul>\n" +
            "<p>z</p>"
        XCTAssertEqual(try ERBLogic.beautify(input), expected)
    }

    func testBeautifyMultilineScriptHasNoExtraBlankLine() throws {
        let input = "<div><script>\nvar a = <%= a %>;\n</script><p>x</p></div>"
        let expected = "<div>\n" +
            "  <script>\n" +
            "\n" +
            "var a = <%= a %>;\n" +
            "  </script>\n" +
            "  <p>x</p>\n" +
            "</div>"
        XCTAssertEqual(try ERBLogic.beautify(input), expected)
    }

    func testBeautifyBranchTagsAlignWithOpener() throws {
        let input = "<% case x %><% when 1 %><br><% else %><p>b</p><% end %>"
        let expected = "<% case x %>\n" +
            "<% when 1 %>\n" +
            "  <br>\n" +
            "<% else %>\n" +
            "  <p>b</p>\n" +
            "<% end %>"
        XCTAssertEqual(try ERBLogic.beautify(input), expected)
    }

    func testMinifyPreservesERBTagsAndDropsComments() throws {
        let input = "<ul>\n  <% items.each do |item| %>\n    <li><%= item.name %></li>\n  <% end %>\n  <%# comment %>\n</ul>"
        XCTAssertEqual(
            try ERBLogic.minify(input),
            "<ul><% items.each do |item| %><li><%= item.name %></li><% end %></ul>"
        )
    }

    func testEmptyInputThrows() {
        XCTAssertThrowsError(try ERBLogic.beautify("  ")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
        XCTAssertThrowsError(try ERBLogic.minify("\n")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
    }

    func testMalformedInputThrows() {
        XCTAssertThrowsError(try ERBLogic.beautify("<% if user")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("ERB 标签未闭合（缺少 %>）"))
        }
        XCTAssertThrowsError(try ERBLogic.minify("<div><% end </div>")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("ERB 标签未闭合（缺少 %>）"))
        }
    }
}
