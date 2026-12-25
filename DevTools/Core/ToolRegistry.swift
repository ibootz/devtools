import Foundation

struct ToolGroup: Identifiable {
    let category: ToolCategory
    let tools: [Tool]
    var id: ToolCategory { category }
}

/// 工具注册表：新增一个工具只需在这里加一行，再写它的工具目录。
@MainActor
final class ToolRegistry {
    static let shared = ToolRegistry()

    let tools: [Tool]

    private init() {
        tools = [
            UnixTimeTool.tool,
            JSONFormatterTool.tool,
            Base64EncodeTool.tool,
            Base64ImageTool.tool,
            JWTTool.tool,
            RegexTesterTool.tool,
            URLEncodeTool.tool,
            QueryStringParserTool.tool,
            HTMLEncodeTool.tool,
            BackslashEscapeTool.tool,
            UUIDTool.tool,
            HTMLPreviewTool.tool,
            TextDiffTool.tool,
            YAMLToJSONTool.tool,
            JSONToYAMLTool.tool,
            NumberBaseTool.tool,
            HTMLTool.tool,
            CSSTool.tool,
            JSTool.tool,
            ERBTool.tool,
            LESSTool.tool,
            SCSSTool.tool,
            XMLTool.tool,
            LoremIpsumTool.tool,
            QRCodeTool.tool,
            StringInspectTool.tool,
            JSON2CSVTool.tool,
            CSV2JSONTool.tool,
            HashingTool.tool,
            HTMLToJSXTool.tool,
            MarkdownPreviewTool.tool,
            SQLTool.tool,
            StringCaseConverterTool.tool,
            CronParserTool.tool,
            ColorToolsTool.tool,
            PHP2JSONTool.tool,
            JSON2PHPTool.tool,
            PHPSerializerTool.tool,
            PHPUnserializerTool.tool,
            RandomStringGeneratorTool.tool,
            SVGToCSSTool.tool,
            CurlToCodeTool.tool,
            QuickTypeTool.tool,
            CertDecoderTool.tool,
            Hex2ASCIITool.tool,
            ASCII2HexTool.tool,
            LineSortDedupeTool.tool,
        ]
    }

    func tool(withID id: Tool.ID?) -> Tool? {
        guard let id else { return nil }
        return tools.first { $0.id == id }
    }

    /// 按名称、简介、关键词过滤；空查询返回全部
    func filteredTools(matching query: String) -> [Tool] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return tools }
        return tools.filter { tool in
            tool.name.lowercased().contains(q)
                || tool.subtitle.lowercased().contains(q)
                || tool.keywords.contains { $0.lowercased().contains(q) }
        }
    }

    /// 按分类分组，保持注册顺序
    func groupedTools(matching query: String) -> [ToolGroup] {
        let filtered = filteredTools(matching: query)
        return ToolCategory.allCases.compactMap { category in
            let items = filtered.filter { $0.category == category }
            return items.isEmpty ? nil : ToolGroup(category: category, tools: items)
        }
    }
}
