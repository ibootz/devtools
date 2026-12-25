import XCTest
@testable import DevTools

@MainActor
final class ToolRegistryTests: XCTestCase {
    private let registry = ToolRegistry.shared

    /// 名称、简介、每个关键词的任意大小写写法都要能搜到该工具。
    func testEveryToolIsFoundByItsOwnMetadata() {
        for tool in registry.tools {
            for text in [tool.name, tool.subtitle] + tool.keywords {
                for query in [text, text.lowercased(), text.uppercased(), "  \(text)\n"] {
                    XCTAssertTrue(
                        registry.filteredTools(matching: query).contains { $0.id == tool.id },
                        "\(tool.id) 搜不到：\(query)"
                    )
                }
            }
            XCTAssertEqual(registry.tool(withID: tool.id)?.name, tool.name)
        }
        XCTAssertNil(registry.tool(withID: nil))
    }

    func testBlankAndUnmatchedQueries() {
        XCTAssertEqual(registry.filteredTools(matching: " \n\t").map(\.id), registry.tools.map(\.id))
        XCTAssertTrue(registry.filteredTools(matching: "没有这个工具").isEmpty)
        XCTAssertTrue(registry.groupedTools(matching: "没有这个工具").isEmpty)
    }

    /// 空格隔开的多个词须全部命中，顺序不限，可分别命中名称与关键词。
    func testMultipleTermsMustAllMatch() {
        for query in ["yaml json", "json  yaml", "对比 diff"] {
            XCTAssertFalse(registry.filteredTools(matching: query).isEmpty, query)
        }
        XCTAssertTrue(registry.filteredTools(matching: "yaml 二维码").isEmpty)
    }

    /// 各分类数量取自 README「工具一览」。
    func testGroupingKeepsCategoryAndRegistrationOrder() {
        let groups = registry.groupedTools(matching: "")
        XCTAssertEqual(groups.map(\.category), ToolCategory.allCases)
        XCTAssertEqual(groups.map(\.tools.count), [9, 9, 6, 18, 5])

        for query in ["", "json", "转换", "css"] {
            let filtered = registry.filteredTools(matching: query)
            for group in registry.groupedTools(matching: query) {
                XCTAssertFalse(group.tools.isEmpty)
                XCTAssertEqual(group.tools.map(\.id), filtered.filter { $0.category == group.category }.map(\.id))
            }
        }
    }
}
