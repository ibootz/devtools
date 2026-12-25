import XCTest
@testable import DevTools

@MainActor
final class SmokeTests: XCTestCase {
    func testToolRegistryLoads() {
        XCTAssertFalse(ToolRegistry.shared.tools.isEmpty)
    }

    /// 47 个工具 id 全集（顺序与注册表一致）。
    private static let allToolIDs: [String] = [
        "unixtime", "jsonformatter", "base64encode", "base64image", "jwt",
        "regextester", "urlencode", "querystringparser", "htmlencode", "backslash",
        "uuidtool", "htmlpreview", "textdiff", "yaml2json", "json2yaml",
        "numberbase", "htmlformatter", "cssformatter", "jsformatter", "erbformatter",
        "lessformatter", "scssformatter", "xmlformatter", "loremipsum", "qrcode",
        "stringinspect", "json2csv", "csv2json", "hashing", "html2jsx",
        "markdownpreview", "sqlformatter", "stringcaseconverter", "cronparser", "colortools",
        "php2json", "json2php", "phpserializer", "phpunserializer", "randomstringgenerator",
        "svg2css", "curl2code", "quicktype", "certdecoder", "hex2ascii",
        "ascii2hex", "linesortdedupe",
    ]

    func testToolRegistryCoversAll47Tools() {
        let ids = ToolRegistry.shared.tools.map(\.id)
        XCTAssertEqual(ids.count, 47)
        XCTAssertEqual(ids, Self.allToolIDs)
        XCTAssertEqual(Set(ids).count, 47)
    }

    func testToolMetadataIsComplete() {
        for tool in ToolRegistry.shared.tools {
            XCTAssertFalse(tool.id.isEmpty, "id 为空")
            XCTAssertFalse(tool.name.isEmpty, "\(tool.id) name 为空")
            XCTAssertFalse(tool.subtitle.isEmpty, "\(tool.id) subtitle 为空")
            XCTAssertFalse(tool.icon.isEmpty, "\(tool.id) icon 为空")
            XCTAssertFalse(tool.keywords.isEmpty, "\(tool.id) keywords 为空")
        }
        let names = ToolRegistry.shared.tools.map(\.name)
        XCTAssertEqual(Set(names).count, 47, "工具名称存在重复")
    }

    func testToolRegistryLookupAndSearch() {
        let registry = ToolRegistry.shared
        XCTAssertEqual(registry.tool(withID: "unixtime")?.id, "unixtime")
        XCTAssertNil(registry.tool(withID: "not-a-tool"))
        XCTAssertEqual(registry.filteredTools(matching: "").count, 47)
        XCTAssertTrue(registry.filteredTools(matching: "base64").contains { $0.id == "base64encode" })
        XCTAssertTrue(registry.filteredTools(matching: "base64").contains { $0.id == "base64image" })
        let grouped = registry.groupedTools(matching: "")
        XCTAssertEqual(grouped.flatMap(\.tools).count, 47)
        XCTAssertEqual(grouped.reduce(0) { $0 + $1.tools.count }, 47)
    }
}
