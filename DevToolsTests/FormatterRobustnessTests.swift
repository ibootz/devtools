import XCTest
@testable import DevTools

/// 各格式化工具共同的要求：结果稳定，深嵌套与未闭合的输入不崩溃、不长时间占住主线程。
final class FormatterRobustnessTests: XCTestCase {

    private struct Language {
        let name: String
        let sample: String
        let beautify: (String) throws -> String
        let minify: (String) throws -> String
    }

    private let languages: [Language] = [
        Language(
            name: "JS",
            sample: "class A { static x = 1\n *g() { yield* b } }\nfor (;;) { if (a) b\nelse c }\nx = `a${{ b: `c` }.b}` / /d'/g.lastIndex",
            beautify: { try JSLogic.beautify($0) }, minify: JSLogic.minify),
        Language(
            name: "CSS", sample: "@media (min-width: 1px) and (color) { a > b, c :hover { color : red ; --x: { y: z } } }",
            beautify: { try CSSLogic.beautify($0) }, minify: CSSLogic.minify),
        Language(
            name: "LESS", sample: ".m(@a; @b: 2) when (@a > 1) { width: ~\"calc(1px + @{b})\"; &:hover { .n(); } }",
            beautify: { try LESSLogic.beautify($0) }, minify: LESSLogic.minify),
        Language(
            name: "SCSS", sample: "$m: (a: 1, b: (c: 2)); @each $k, $v in $m { .#{$k} { &-x { width: -$v; } } }",
            beautify: { try SCSSLogic.beautify($0) }, minify: SCSSLogic.minify),
        Language(
            name: "SQL", sample: "with a as (select 1) select case when b then 'x' else null end from a left join c on a.i = c.i where d in (1, 2)",
            beautify: { try SQLLogic.beautify($0) }, minify: SQLLogic.minify),
        Language(
            name: "HTML",
            sample: "<div>a <b>b</b>c<pre> d\n e</pre><script>\nif (a < b) {}\n</script><select><option>f</select><textarea>\n g</textarea></div>",
            beautify: { try HTMLLogic.beautify($0) }, minify: HTMLLogic.minify),
        Language(
            name: "ERB", sample: "<ul><% a.each do |b| %><li><%= b -%>\n <%- c -%></li><% if d %>e <% else %><br><% end %><% end %></ul>",
            beautify: { try ERBLogic.beautify($0) }, minify: ERBLogic.minify),
        Language(
            name: "XML", sample: "<?xml version=\"1.0\"?><a><b>c <d>e</d></b><f><g/></f><![CDATA[ h ]]></a>",
            beautify: { try XMLLogic.beautify($0) }, minify: XMLLogic.minify),
    ]

    func testBeautifyAndMinifyAreStable() throws {
        for language in languages {
            let beautified = try language.beautify(language.sample)
            let minified = try language.minify(language.sample)
            XCTAssertEqual(try language.beautify(beautified), beautified, language.name)
            XCTAssertEqual(try language.minify(minified), minified, language.name)
            XCTAssertEqual(try language.beautify(minified), beautified, language.name)
        }
    }

    func testDeepNesting() throws {
        let depth = 10_000
        func nested(_ open: String, _ body: String, _ close: String) -> String {
            String(repeating: open, count: depth) + body + String(repeating: close, count: depth)
        }
        let inputs: [String: String] = [
            "JS": "x = " + nested("[", "1", "]"), "CSS": nested("a{", "b:c", "}"), "LESS": nested("a{", "b:c", "}"),
            "SCSS": nested("a{", "b:c", "}"), "SQL": "select " + nested("(", "1", ")"),
            "HTML": nested("<div>", "x", "</div>"), "ERB": nested("<% if a %>", "x", "<% end %>"), "XML": nested("<a>", "x", "</a>"),
        ]
        for language in languages {
            let input = try XCTUnwrap(inputs[language.name])
            assertFinishesQuickly(language.name) {
                XCTAssertFalse(try language.beautify(input).isEmpty)
                XCTAssertFalse(try language.minify(input).isEmpty)
            }
        }
    }

    /// 缩进有上限，否则几万个未闭合标签会让输出膨胀到数 GB。
    func testUnclosedTagsDoNotExplodeOutput() throws {
        let input = String(repeating: "<b>", count: 20_000)
        assertFinishesQuickly("HTML") {
            XCTAssertLessThan(try HTMLLogic.beautify(input).utf8.count, 20_000_000)
        }
    }

    func testHTMLToJSXDeepNestingAndManyScripts() {
        let depth = 10_000
        assertFinishesQuickly("嵌套") {
            let html = String(repeating: "<div>", count: depth) + "x" + String(repeating: "</div>", count: depth)
            XCTAssertFalse(try HTMLToJSXLogic.convert(html).isEmpty)
        }
        assertFinishesQuickly("script") {
            XCTAssertFalse(try HTMLToJSXLogic.convert(String(repeating: "<script>a</script>", count: depth)).isEmpty)
        }
        assertFinishesQuickly("未闭合") {
            XCTAssertFalse(try HTMLToJSXLogic.convert(String(repeating: "<div>", count: depth)).isEmpty)
        }
    }

    func testMarkdownPathologicalInputs() {
        let count = 30_000
        let list = (0..<1_000).map { String(repeating: "  ", count: $0) + "- a" }.joined(separator: "\n")
        let inputs = [
            String(repeating: ">", count: count) + " x",
            String(repeating: "[", count: count) + "x" + String(repeating: "](u)", count: count),
            String(repeating: "[", count: count),
            String(repeating: "![a](", count: count),
            String(repeating: "*a _b ", count: count),
            String(repeating: "*a **b ", count: count),
            String(repeating: "`a``", count: count),
            String(repeating: "<a", count: count),
            list,
        ]
        for (index, input) in inputs.enumerated() {
            assertFinishesQuickly("Markdown \(index)") { XCTAssertFalse(MarkdownPreviewLogic.toHTML(input).isEmpty) }
        }
    }

    func testPreviewAndSVGWithManyUnclosedTags() {
        let count = 100_000
        assertFinishesQuickly("预览") {
            XCTAssertFalse(HTMLPreviewLogic.prepareHTML(String(repeating: "<html ", count: count)).isEmpty)
        }
        assertFinishesQuickly("SVG") {
            XCTAssertThrowsError(try SVGToCSSLogic.convert(String(repeating: "<svg", count: count)))
        }
    }

    /// 优化前这些输入要数十秒或直接耗尽栈；上限留得很宽，只用来发现量级上的退化。
    private func assertFinishesQuickly(_ name: String, line: UInt = #line, _ body: () throws -> Void) {
        let start = Date()
        XCTAssertNoThrow(try body(), name, line: line)
        XCTAssertLessThan(Date().timeIntervalSince(start), 30, name, line: line)
    }
}
