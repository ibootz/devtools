import XCTest
@testable import DevTools

final class HTMLPreviewTests: XCTestCase {
    func testPrepareEmptyInputReturnsPlaceholder() {
        XCTAssertEqual(HTMLPreviewLogic.prepareHTML(""), HTMLPreviewLogic.placeholderDocument)
        XCTAssertEqual(HTMLPreviewLogic.prepareHTML("  \n\t "), HTMLPreviewLogic.placeholderDocument)
        XCTAssertTrue(HTMLPreviewLogic.placeholderDocument.hasPrefix("<!DOCTYPE html>"))
        XCTAssertTrue(HTMLPreviewLogic.placeholderDocument.contains("charset=\"utf-8\""))
        XCTAssertTrue(HTMLPreviewLogic.placeholderDocument.contains("<body></body>"))
    }

    func testPrepareChineseFragmentWrapsWithUTF8() {
        let html = HTMLPreviewLogic.prepareHTML("<p>你好，世界</p>")
        XCTAssertTrue(html.hasPrefix("<!DOCTYPE html>"))
        XCTAssertTrue(html.contains("<meta charset=\"utf-8\">"))
        XCTAssertTrue(html.contains("<body>\n<p>你好，世界</p>\n</body>"))
        XCTAssertTrue(html.hasSuffix("</html>"))
    }

    func testPrepareCompleteDocumentUnchanged() {
        let source = "<!DOCTYPE html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n<title>文档</title>\n</head>\n<body><h1>标题</h1></body>\n</html>"
        XCTAssertEqual(HTMLPreviewLogic.prepareHTML(source), source)
    }

    func testPrepareCompleteDocumentWithoutCharsetInjectsMeta() {
        let html = HTMLPreviewLogic.prepareHTML("<html><head><title>T</title></head><body>中文</body></html>")
        XCTAssertEqual(
            html,
            "<html><head>\n<meta charset=\"utf-8\">\n<title>T</title></head><body>中文</body></html>"
        )
    }

    func testPrepareDoctypeDocumentWithoutHead() {
        let html = HTMLPreviewLogic.prepareHTML("<!DOCTYPE html><html><body>hi</body></html>")
        XCTAssertTrue(html.hasPrefix("<!DOCTYPE html><html>"))
        XCTAssertTrue(html.contains("<meta charset=\"utf-8\">"))
        XCTAssertTrue(html.contains("<body>hi</body></html>"))
    }

    func testPrepareIsIdempotent() {
        let once = HTMLPreviewLogic.prepareHTML("<div>内容</div>")
        XCTAssertEqual(HTMLPreviewLogic.prepareHTML(once), once)
    }

    /// DOCTYPE 前面有别的标签时，浏览器会退回怪异模式。
    func testCharsetIsInsertedAfterDoctype() {
        XCTAssertEqual(
            HTMLPreviewLogic.prepareHTML("<!DOCTYPE html><p>中</p>"),
            "<!DOCTYPE html>\n<meta charset=\"utf-8\">\n<p>中</p>"
        )
    }

    /// 脚本字符串里的标签不是文档结构。
    func testTagsInsideScriptsAreIgnored() {
        XCTAssertEqual(
            HTMLPreviewLogic.prepareHTML("<script>var s = \"<html><head></head></html>\"</script>"),
            "<!DOCTYPE html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n<title>HTML Preview</title>\n</head>\n<body>\n<script>var s = \"<html><head></head></html>\"</script>\n</body>\n</html>"
        )
    }

    /// 正文与 `script` 的 charset 都不是文档编码声明。
    func testCharsetMentionedElsewhereIsNotDeclaration() {
        XCTAssertEqual(
            HTMLPreviewLogic.prepareHTML("<!DOCTYPE html><html><head><title>charset</title></head></html>"),
            "<!DOCTYPE html><html><head>\n<meta charset=\"utf-8\">\n<title>charset</title></head></html>"
        )
    }
}
