import XCTest
@testable import DevTools

final class SVGToCSSTests: XCTestCase {

    func testURLEncodedBasic() throws {
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><path d=\"M0 0h24v24H0z\"/></svg>"
        let expected = """
        background-image: url("data:image/svg+xml,%3Csvg%20xmlns=%22http://www.w3.org/2000/svg%22%20viewBox=%220%200%2024%2024%22%3E%3Cpath%20d=%22M0%200h24v24H0z%22/%3E%3C/svg%3E");
        background-repeat: no-repeat;
        background-size: 24px 24px;
        """
        XCTAssertEqual(try SVGToCSSLogic.convert(svg), expected)
    }

    func testBase64Encoding() throws {
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 10 20\"></svg>"
        let base64 = Data(svg.utf8).base64EncodedString()
        let expected = "background-image: url(\"data:image/svg+xml;base64,\(base64)\");\nbackground-repeat: no-repeat;\nbackground-size: 10px 20px;"
        let options = SVGToCSSOptions(encoding: .base64)
        XCTAssertEqual(try SVGToCSSLogic.convert(svg, options: options), expected)
    }

    func testSelectorAndDisabledOptions() throws {
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 1 1\"></svg>"
        let options = SVGToCSSOptions(
            encoding: .urlEncoded,
            includeBackgroundRepeat: false,
            includeBackgroundSize: false,
            selector: ".icon"
        )
        let expected = """
        .icon {
          background-image: url("data:image/svg+xml,%3Csvg%20xmlns=%22http://www.w3.org/2000/svg%22%20viewBox=%220%200%201%201%22%3E%3C/svg%3E");
        }
        """
        XCTAssertEqual(try SVGToCSSLogic.convert(svg, options: options), expected)
    }

    func testWidthHeightFallbackAndDecimalViewBox() throws {
        let fallback = try SVGToCSSLogic.convert("<svg width=\"48px\" height=\"32px\"><rect/></svg>")
        XCTAssertTrue(fallback.contains("background-size: 48px 32px;"))

        let decimal = try SVGToCSSLogic.convert("<svg viewBox=\"0,0,24.5,12.0\"></svg>")
        XCTAssertTrue(decimal.contains("background-size: 24.5px 12px;"))
    }

    func testXMLDeclarationStrippedAndNoSize() throws {
        let svg = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<svg viewBox=\"0 0 2 3\"></svg>"
        let output = try SVGToCSSLogic.convert(svg)
        XCTAssertFalse(output.contains("%3C?xml"))
        XCTAssertFalse(output.contains("version"))
        XCTAssertTrue(output.hasPrefix("background-image: url(\"data:image/svg+xml,%3Csvg"))
        XCTAssertTrue(output.contains("background-size: 2px 3px;"))

        let noSize = try SVGToCSSLogic.convert("<svg><path/></svg>")
        XCTAssertEqual(noSize, "background-image: url(\"data:image/svg+xml,%3Csvg%20xmlns=%22http://www.w3.org/2000/svg%22%3E%3Cpath/%3E%3C/svg%3E\");\nbackground-repeat: no-repeat;")
    }

    func testSelfClosingSVGAccepted() throws {
        let output = try SVGToCSSLogic.convert("<svg viewBox=\"0 0 8 8\" />")
        XCTAssertTrue(output.contains("background-size: 8px 8px;"))
    }

    func testURLEncodeCharacters() {
        XCTAssertEqual(SVGToCSSLogic.urlEncode("<a b=\"c\">#%"), "%3Ca%20b=%22c%22%3E%23%25")
    }

    func testEmptyAndInvalidInputThrow() {
        XCTAssertThrowsError(try SVGToCSSLogic.convert("  \n ")) { error in
            XCTAssertEqual(error as? SVGToCSSError, .emptyInput)
        }
        XCTAssertThrowsError(try SVGToCSSLogic.convert("<div>hello</div>")) { error in
            guard case .invalidSVG = error as? SVGToCSSError else {
                return XCTFail("应为 invalidSVG，实际为 \(error)")
            }
        }
        XCTAssertThrowsError(try SVGToCSSLogic.convert("<svg><path/>")) { error in
            guard case .invalidSVG = error as? SVGToCSSError else {
                return XCTFail("应为 invalidSVG，实际为 \(error)")
            }
        }
    }

    /// 尺寸只看根元素：注释、子元素与同名后缀的属性都不算。
    func testSizeComesFromRootElement() throws {
        XCTAssertFalse(try SVGToCSSLogic.convert("<svg><rect width=\"5\" height=\"6\"/></svg>").contains("background-size"))
        XCTAssertTrue(try SVGToCSSLogic.convert("<!-- viewBox=\"0 0 1 1\" --><svg viewBox=\"0 0 24 24\"></svg>").hasSuffix("background-size: 24px 24px;"))
        XCTAssertTrue(try SVGToCSSLogic.convert("<svg data-viewBox=\"0 0 1 1\" viewBox=\"0 0 2 3\"></svg>").hasSuffix("background-size: 2px 3px;"))
    }

    /// `infpx` 不是合法的 CSS 长度。
    func testSizeMustBeFinite() throws {
        XCTAssertFalse(try SVGToCSSLogic.convert("<svg viewBox=\"0 0 1e400 5\"></svg>").contains("background-size"))
    }

    /// 作为图片加载的 SVG 缺少命名空间时不显示；补全后的结果要能按 XML 解析。
    func testMissingNamespacesAreAdded() throws {
        let complete = "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"
        XCTAssertEqual(try SVGToCSSLogic.normalize("<svg/>"), complete)
        XCTAssertEqual(try SVGToCSSLogic.normalize(complete), complete)
        let linked = try SVGToCSSLogic.normalize("<!-- 图标 --><svg viewBox=\"0 0 1 1\"><use xlink:href=\"#a\"/></svg>")
        XCTAssertNoThrow(try XMLDocument(xmlString: linked))
        XCTAssertTrue(linked.contains("xmlns:xlink=\"http://www.w3.org/1999/xlink\""))
    }

    func testSVGOnlyInsideCommentIsRejected() {
        XCTAssertThrowsError(try SVGToCSSLogic.convert("<!-- <svg></svg> --><div/>")) { error in
            XCTAssertEqual(error as? SVGToCSSError, .invalidSVG("未找到 <svg> 标签。"))
        }
    }
}
