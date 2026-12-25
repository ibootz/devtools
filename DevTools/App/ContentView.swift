import SwiftUI

struct ContentView: View {
    @State private var searchText = ""
    @State private var selectedToolID: Tool.ID? = ToolRegistry.shared.tools.first?.id

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedToolID) {
                ForEach(ToolRegistry.shared.groupedTools(matching: searchText)) { group in
                    Section(group.category.rawValue) {
                        ForEach(group.tools) { tool in
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tool.name)
                                    Text(tool.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            } icon: {
                                Image(systemName: tool.icon)
                            }
                            .tag(tool.id)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .searchable(text: $searchText, placement: .sidebar, prompt: "搜索工具")
            .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 340)
            .overlay {
                if ToolRegistry.shared.filteredTools(matching: searchText).isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
        } detail: {
            if let tool = ToolRegistry.shared.tool(withID: selectedToolID) {
                // 切换工具时强制重建，避免上一个工具的输入残留。
                ToolView(tool: tool)
                    .id(tool.id)
            } else {
                ContentUnavailableView(
                    "未选择工具",
                    systemImage: "wrench.and.screwdriver",
                    description: Text("从左侧列表选择一个工具")
                )
            }
        }
        .frame(minWidth: 900, minHeight: 600)
    }
}
