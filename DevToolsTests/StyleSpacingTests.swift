import XCTest
@testable import DevTools

/// CSS / LESS / SCSS 共用引擎的空白规则：有含义的空白必须保留，无含义的才能增删。
final class StyleSpacingTests: XCTestCase {

    private struct Case {
        let input: String
        let pretty: String
        let compact: String
        let line: UInt

        init(_ input: String, pretty: String, compact: String, line: UInt = #line) {
            self.input = input
            self.pretty = pretty
            self.compact = compact
            self.line = line
        }
    }

    private func check(_ cases: [Case], lineComments: Bool = true) throws {
        for item in cases {
            let pretty = try CSSStyleEngine.beautify(item.input, options: FormatterOptions(), lineComments: lineComments)
            XCTAssertEqual(pretty, item.pretty, "美化", line: item.line)
            XCTAssertEqual(
                try CSSStyleEngine.minify(item.input, lineComments: lineComments), item.compact, "压缩", line: item.line)
            XCTAssertEqual(
                try CSSStyleEngine.beautify(pretty, options: FormatterOptions(), lineComments: lineComments),
                pretty, "再次美化应不变", line: item.line)
            XCTAssertEqual(
                try CSSStyleEngine.minify(pretty, lineComments: lineComments), item.compact,
                "先美化再压缩应一致", line: item.line)
        }
    }

    /// 只关心选择器时，规则体固定为 `{x:y}`。
    private func selector(_ input: String, _ pretty: String, _ compact: String, line: UInt = #line) -> Case {
        Case(input + "{x:y}", pretty: pretty + " {\n  x: y;\n}", compact: compact + "{x:y}", line: line)
    }

    /// 只关心声明时，固定包在 `.a{}` 里。
    private func declaration(_ input: String, _ pretty: String, _ compact: String, line: UInt = #line) -> Case {
        Case(".a{" + input + "}", pretty: ".a {\n  " + pretty + ";\n}", compact: ".a{" + compact + "}", line: line)
    }

    func testDescendantCombinatorIsKept() throws {
        try check([
            selector(".a :hover", ".a :hover", ".a :hover"),
            selector(".a:hover", ".a:hover", ".a:hover"),
            selector(":not(.a) .b", ":not(.a) .b", ":not(.a) .b"),
            selector(":not(.a).b", ":not(.a).b", ":not(.a).b"),
            selector("[x] .b", "[x] .b", "[x] .b"),
            selector("[x].b", "[x].b", "[x].b"),
            selector("a [x]", "a [x]", "a [x]"),
            selector("a[x]", "a[x]", "a[x]"),
            selector("a ::before", "a ::before", "a ::before"),
            selector(".a\n\t.b", ".a .b", ".a .b"),
            selector(":is(.a :hover, b) *", ":is(.a :hover, b) *", ":is(.a :hover,b) *")
        ])
    }

    func testCombinatorsAreNormalized() throws {
        try check([
            selector("a>b+c~d , e", "a > b + c ~ d, e", "a>b+c~d,e"),
            selector("a:has( > b )", "a:has(> b)", "a:has(>b)"),
            selector("li:nth-child( 2n+1 )", "li:nth-child(2n + 1)", "li:nth-child(2n+1)"),
            selector("li:nth-child(+3)", "li:nth-child(+3)", "li:nth-child(+3)")
        ])
    }

    func testAttributeOperators() throws {
        try check([
            selector("[class~=\"x\"]", "[class~=\"x\"]", "[class~=\"x\"]"),
            selector("[ a = \"x\" i ]", "[a=\"x\" i]", "[a=\"x\" i]"),
            selector("[a^=\"x\"]", "[a^=\"x\"]", "[a^=\"x\"]")
        ])
    }

    func testEscapedPunctuationStaysInName() throws {
        try check([
            selector(".sm\\:w-\\[10px\\]", ".sm\\:w-\\[10px\\]", ".sm\\:w-\\[10px\\]"),
            selector(".a\\+b", ".a\\+b", ".a\\+b")
        ])
    }

    func testValueOperatorsKeepSourceSpacing() throws {
        try check([
            declaration("width:calc(100% + 10px)", "width: calc(100% + 10px)", "width:calc(100% + 10px)"),
            declaration("width:calc(100% - (2 * 1px))", "width: calc(100% - (2 * 1px))", "width:calc(100% - (2 * 1px))"),
            declaration("margin:-1px +2px", "margin: -1px +2px", "margin:-1px +2px"),
            declaration("grid-template-columns:[full] 1fr [end]",
                        "grid-template-columns: [full] 1fr [end]", "grid-template-columns:[full] 1fr [end]"),
            declaration("filter:progid:DX.M(a='1', b=2)", "filter: progid:DX.M(a='1', b=2)", "filter:progid:DX.M(a='1',b=2)"),
            declaration("color : red ! important", "color: red !important", "color:red!important")
        ])
    }

    func testAtRulePreludes() throws {
        try check([
            selector("@media (width>=600px) and (height <= 1px)",
                     "@media (width>=600px) and (height <= 1px)", "@media (width>=600px) and (height <= 1px)"),
            selector("@media(min-width:1px)and(max-width:2px)",
                     "@media (min-width: 1px) and (max-width: 2px)", "@media (min-width:1px) and (max-width:2px)"),
            selector("@page :first", "@page :first", "@page :first"),
            selector("@supports selector(a:has(>b))", "@supports selector(a:has(> b))", "@supports selector(a:has(>b))")
        ])
    }

    func testCommentsDoNotChangeMeaning() throws {
        XCTAssertEqual(try CSSLogic.minify(".a/* x */.b{x:y}"), ".a.b{x:y}")
        XCTAssertEqual(try CSSLogic.minify(".a /* x */.b{x:y}"), ".a .b{x:y}")
        XCTAssertEqual(try CSSLogic.minify(".a{margin:1px/* x */2px}"), ".a{margin:1px 2px}")
        XCTAssertEqual(try CSSLogic.beautify(".a/* x */.b{x:y}"), ".a/* x */.b {\n  x: y;\n}")
        // 行注释落在语句中间时，合并成一行会把后面的代码注释掉。
        XCTAssertEqual(try SCSSLogic.beautify(".a, // n\n.b{x:y}"), ".a, /* n */ .b {\n  x: y;\n}")
        XCTAssertEqual(try SCSSLogic.minify("$m:(\n  a: 1, // n\n  b: 2\n);"), "$m:(a:1,b:2);")
    }

    func testSCSSSyntax() throws {
        try check([
            selector("@if $a==1", "@if $a==1", "@if $a==1"),
            selector("@if $a != 1", "@if $a != 1", "@if $a != 1"),
            selector("@else if($a >= 1)", "@else if ($a >= 1)", "@else if ($a >= 1)"),
            selector("#{$a}.b #{$c}-d", "#{$a}.b #{$c}-d", "#{$a}.b #{$c}-d"),
            selector("font: bold", "font: bold", "font: bold"),
            declaration("width:if($a, 1px, 2px)", "width: if($a, 1px, 2px)", "width:if($a,1px,2px)"),
            declaration("@extend .b:hover", "@extend .b:hover", "@extend .b:hover"),
            declaration("@include m($a:1)", "@include m($a: 1)", "@include m($a:1)"),
            declaration("#{$p}-top:1px", "#{$p}-top: 1px", "#{$p}-top:1px"),
            declaration("@apply hover:b focus:c", "@apply hover:b focus:c", "@apply hover:b focus:c")
        ])
    }

    func testLESSSyntax() throws {
        try check([
            selector(".m(@a:1; @b:2) when (@a>1) and (@b = 2)",
                     ".m(@a: 1; @b: 2) when (@a>1) and (@b = 2)", ".m(@a:1;@b:2) when (@a>1) and (@b = 2)"),
            selector(".@{n}-x :hover", ".@{n}-x :hover", ".@{n}-x :hover"),
            selector("@{n} .b>c", "@{n} .b > c", "@{n} .b>c"),
            declaration("width:~\"calc(1px)\"", "width: ~\"calc(1px)\"", "width:~\"calc(1px)\""),
            declaration("&:extend(.b all)", "&:extend(.b all)", "&:extend(.b all)"),
            declaration("#ns>.m(@a:1)", "#ns > .m(@a: 1)", "#ns>.m(@a:1)"),
            declaration("@rules()", "@rules()", "@rules()")
        ])
    }
}
