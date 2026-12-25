import XCTest
@testable import DevTools

final class HTMLEncodeTests: XCTestCase {

    func testEncodeSpecialCharacters() {
        XCTAssertEqual(
            HTMLEncodeLogic.encode("<h1>Hello & 'World' \"x\"</h1>"),
            "&lt;h1&gt;Hello &amp; &#39;World&#39; &quot;x&quot;&lt;/h1&gt;"
        )
        XCTAssertEqual(HTMLEncodeLogic.encode("a < b && c > d"), "a &lt; b &amp;&amp; c &gt; d")
        XCTAssertEqual(HTMLEncodeLogic.encode("plain text"), "plain text")
        XCTAssertEqual(HTMLEncodeLogic.encode(""), "")
    }

    func testEncodeNonASCIIOptions() {
        XCTAssertEqual(HTMLEncodeLogic.encode("<© 中>"), "&lt;© 中&gt;")
        XCTAssertEqual(
            HTMLEncodeLogic.encode("<© 中>", options: HTMLEncodeOptions(encodeNonASCII: true)),
            "&lt;&copy; &#x4E2D;&gt;"
        )
        XCTAssertEqual(
            HTMLEncodeLogic.encode(
                "<© 中>",
                options: HTMLEncodeOptions(encodeNonASCII: true, useDecimalFormat: true)
            ),
            "&lt;&copy; &#20013;&gt;"
        )
        XCTAssertEqual(
            HTMLEncodeLogic.encode(
                "<© 中>",
                options: HTMLEncodeOptions(encodeNonASCII: true, useNamedReferences: false)
            ),
            "&#x3C;&#xA9; &#x4E2D;&#x3E;"
        )
        XCTAssertEqual(
            HTMLEncodeLogic.encode("😀", options: HTMLEncodeOptions(encodeNonASCII: true)),
            "&#x1F600;"
        )
        XCTAssertEqual(
            HTMLEncodeLogic.encode("\u{00A0}", options: HTMLEncodeOptions(encodeNonASCII: true)),
            "&nbsp;"
        )
    }

    func testEncodeWithoutNamedReferences() {
        XCTAssertEqual(
            HTMLEncodeLogic.encode("<&>\"'", options: HTMLEncodeOptions(useNamedReferences: false)),
            "&#x3C;&#x26;&#x3E;&#x22;&#39;"
        )
        XCTAssertEqual(
            HTMLEncodeLogic.encode(
                "<&>\"'",
                options: HTMLEncodeOptions(useNamedReferences: false, useDecimalFormat: true)
            ),
            "&#60;&#38;&#62;&#34;&#39;"
        )
    }

    func testDecodeNamedAndNumericEntities() {
        XCTAssertEqual(
            HTMLEncodeLogic.decode("&lt;b&gt;Tom &amp; Jerry &quot;x&quot; &#39;y&#39;&lt;/b&gt;"),
            "<b>Tom & Jerry \"x\" 'y'</b>"
        )
        XCTAssertEqual(
            HTMLEncodeLogic.decode("&copy; &#169; &#xA9; &#x1F600; &apos; &nbsp;"),
            "© © © 😀 ' \u{00A0}"
        )
        XCTAssertEqual(
            HTMLEncodeLogic.decode("&Alpha;&alpha;&hellip;&mdash;&euro;"),
            "Αα…—€"
        )
        XCTAssertEqual(HTMLEncodeLogic.decode("&lt;&gt;&amp;&quot;"), "<>&\"")
        XCTAssertEqual(HTMLEncodeLogic.decode("plain text"), "plain text")
        XCTAssertEqual(HTMLEncodeLogic.decode(""), "")
    }

    func testDecodeUnknownEntitiesPreserved() {
        XCTAssertEqual(
            HTMLEncodeLogic.decode("&bogus; &amp; &#xZZ; &#; &; &amp &copy"),
            "&bogus; & &#xZZ; &#; &; &amp &copy"
        )
        XCTAssertEqual(HTMLEncodeLogic.decode("a & b"), "a & b")
        XCTAssertEqual(HTMLEncodeLogic.decode("&#x110000;"), "&#x110000;")
        XCTAssertEqual(HTMLEncodeLogic.decode("&#xD800;"), "&#xD800;")
        XCTAssertEqual(HTMLEncodeLogic.decode("&#999999999999999999999;"), "&#999999999999999999999;")
        // & 后面没有分号或超过扫描长度，原样保留
        XCTAssertEqual(HTMLEncodeLogic.decode("&" + String(repeating: "a", count: 40) + ";"), "&" + String(repeating: "a", count: 40) + ";")
    }

    func testRoundTrip() {
        let samples = [
            "<div class=\"x\">中文 & 'English' © 😀</div>",
            "a < b && c > d",
            "line1\nline2\t&amp;",
            "",
        ]
        for sample in samples {
            let encoded = HTMLEncodeLogic.encode(
                sample,
                options: HTMLEncodeOptions(encodeNonASCII: true, useNamedReferences: true, useDecimalFormat: false)
            )
            XCTAssertEqual(HTMLEncodeLogic.decode(encoded), sample)
        }
    }

    func testDecodeKeepsSignedNumericReferences() {
        // HTML 数字字符引用只能由数字组成，带正负号的是格式不完整的实体
        for text in ["&#+65;", "&#x+41;", "&#X+41;", "&#-0;", "&#x-0;"] {
            XCTAssertEqual(HTMLEncodeLogic.decode(text), text)
        }
        XCTAssertEqual(HTMLEncodeLogic.decode("&#00065;&#X41;"), "AA")
    }
}
