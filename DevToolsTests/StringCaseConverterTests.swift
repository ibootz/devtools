import XCTest
@testable import DevTools

final class StringCaseConverterTests: XCTestCase {

    func testWordSplitting() {
        XCTAssertEqual(StringCaseConverterLogic.words(in: "HTTPServer"), ["HTTP", "Server"])
        XCTAssertEqual(StringCaseConverterLogic.words(in: "parseHTTPSResponse"), ["parse", "HTTPS", "Response"])
        XCTAssertEqual(StringCaseConverterLogic.words(in: "userID2Name"), ["user", "ID2", "Name"])
        XCTAssertEqual(StringCaseConverterLogic.words(in: "hello_world-test.case"), ["hello", "world", "test", "case"])
        XCTAssertEqual(StringCaseConverterLogic.words(in: "Hello, world!"), ["Hello", "world"])
        XCTAssertEqual(StringCaseConverterLogic.words(in: "version 2 beta"), ["version", "2", "beta"])
        XCTAssertEqual(StringCaseConverterLogic.words(in: "   "), [])
        XCTAssertEqual(StringCaseConverterLogic.words(in: ""), [])
    }

    func testAllStylesFromCamelCase() {
        let input = "helloWorld"
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .camelCase), "helloWorld")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .pascalCase), "HelloWorld")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .snakeCase), "hello_world")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .constantCase), "HELLO_WORLD")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .kebabCase), "hello-world")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .trainCase), "Hello-World")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .dotCase), "hello.world")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .pathCase), "hello/world")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .titleCase), "Hello World")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .sentenceCase), "Hello world")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .lowercase), "hello world")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .uppercase), "HELLO WORLD")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .flatcase), "helloworld")
        XCTAssertEqual(StringCaseConverterLogic.convert(input, to: .cobolCase), "HELLO-WORLD")
    }

    func testAcronymHandling() {
        XCTAssertEqual(StringCaseConverterLogic.convert("HTTPServer", to: .camelCase), "httpServer")
        XCTAssertEqual(StringCaseConverterLogic.convert("HTTPServer", to: .pascalCase), "HttpServer")
        XCTAssertEqual(StringCaseConverterLogic.convert("HTTPServer", to: .snakeCase), "http_server")
        XCTAssertEqual(StringCaseConverterLogic.convert("HTTPServer", to: .constantCase), "HTTP_SERVER")
        XCTAssertEqual(StringCaseConverterLogic.convert("HTTPServer", to: .kebabCase), "http-server")
        XCTAssertEqual(StringCaseConverterLogic.convert("HTTPServer", to: .titleCase), "Http Server")

        XCTAssertEqual(StringCaseConverterLogic.words(in: "XMLHttpRequest"), ["XML", "Http", "Request"])
        XCTAssertEqual(StringCaseConverterLogic.convert("XMLHttpRequest", to: .camelCase), "xmlHttpRequest")
        XCTAssertEqual(StringCaseConverterLogic.convert("XMLHttpRequest", to: .pascalCase), "XmlHttpRequest")
        XCTAssertEqual(StringCaseConverterLogic.convert("XMLHttpRequest", to: .snakeCase), "xml_http_request")
        XCTAssertEqual(StringCaseConverterLogic.convert("XMLHttpRequest", to: .constantCase), "XML_HTTP_REQUEST")
    }

    func testNumbersInWords() {
        XCTAssertEqual(StringCaseConverterLogic.convert("userID2Name", to: .camelCase), "userId2Name")
        XCTAssertEqual(StringCaseConverterLogic.convert("userID2Name", to: .pascalCase), "UserId2Name")
        XCTAssertEqual(StringCaseConverterLogic.convert("userID2Name", to: .snakeCase), "user_id2_name")
        XCTAssertEqual(StringCaseConverterLogic.convert("userID2Name", to: .kebabCase), "user-id2-name")

        XCTAssertEqual(StringCaseConverterLogic.convert("version 2 beta", to: .camelCase), "version2Beta")
        XCTAssertEqual(StringCaseConverterLogic.convert("version 2 beta", to: .snakeCase), "version_2_beta")
        XCTAssertEqual(StringCaseConverterLogic.convert("version 2 beta", to: .constantCase), "VERSION_2_BETA")
        XCTAssertEqual(StringCaseConverterLogic.convert("v2", to: .snakeCase), "v2")
    }

    func testUnicodeAndEmptyInput() {
        XCTAssertEqual(StringCaseConverterLogic.convert("café au lait", to: .camelCase), "caféAuLait")
        XCTAssertEqual(StringCaseConverterLogic.convert("café au lait", to: .snakeCase), "café_au_lait")
        XCTAssertEqual(StringCaseConverterLogic.convert("你好世界", to: .snakeCase), "你好世界")
        XCTAssertEqual(StringCaseConverterLogic.convert("", to: .snakeCase), "")
        XCTAssertEqual(StringCaseConverterLogic.convert("   ", to: .titleCase), "")
        XCTAssertEqual(StringCaseConverterLogic.convert("---", to: .kebabCase), "")
        XCTAssertEqual(StringCaseConverterLogic.convert("Hello, world!", to: .titleCase), "Hello World")
        XCTAssertEqual(StringCaseConverterLogic.convert("Hello, world!", to: .snakeCase), "hello_world")
    }

    func testConvertAllCoverage() {
        let results = StringCaseConverterLogic.convertAll("HTTPServer")
        XCTAssertEqual(results.count, 14)
        XCTAssertEqual(Set(results.map(\.style)), Set(StringCaseStyle.allCases))
        XCTAssertEqual(Set(results.map(\.id)).count, 14)
        XCTAssertFalse(results.contains { $0.value.isEmpty })
        XCTAssertEqual(results.first { $0.style == .snakeCase }?.value, "http_server")
        XCTAssertEqual(results.first { $0.style == .snakeCase }?.title, "snake_case")
    }

    /// 首字母用 Unicode 标题大小写映射，期望值取自 Python `str.title()`。
    func testCapitalizationUsesTitlecaseMapping() {
        XCTAssertEqual(StringCaseConverterLogic.convert("ßa straße", to: .titleCase), "Ssa Straße")
        XCTAssertEqual(StringCaseConverterLogic.convert("\u{1C6}ungla", to: .pascalCase), "\u{1C5}ungla")
        XCTAssertEqual(StringCaseConverterLogic.convert("\u{FB01}ne", to: .sentenceCase), "Fine")
        XCTAssertEqual(StringCaseConverterLogic.convert("e\u{301}cole", to: .titleCase), "E\u{301}cole")
        XCTAssertEqual(StringCaseConverterLogic.convert("ßa", to: .constantCase), "SSA")
    }
}
