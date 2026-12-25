import SwiftUI

struct ContentView: View {
    @State private var library: ToolLibrary
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var searchRequest = 0

    init(library: ToolLibrary? = nil) {
        _library = State(initialValue: library ?? ToolLibrary())
    }

    private var selectedTool: Tool? { ToolRegistry.shared.tool(withID: library.selection) }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(library: library, searchRequest: searchRequest)
                .navigationSplitViewColumnWidth(min: 200, ideal: 232, max: 320)
        } detail: {
            detail
        }
        .frame(minWidth: 860, minHeight: 560)
        .focusedSceneValue(\.libraryActions, LibraryActions(
            search: {
                columns = .all
                searchRequest += 1
            },
            toggleFavorite: {
                if let id = library.selection { library.toggleFavorite(id) }
            }
        ))
    }

    @ViewBuilder
    private var detail: some View {
        if let selectedTool {
            ZStack {
                // 最近用过的工具保持存活，切换不丢输入；隐藏的禁用，避免响应快捷键与焦点。
                ForEach(library.alive.compactMap(ToolRegistry.shared.tool(withID:))) { tool in
                    let isCurrent = tool.id == selectedTool.id
                    ToolView(tool: tool)
                        .opacity(isCurrent ? 1 : 0)
                        .disabled(!isCurrent)
                        .allowsHitTesting(isCurrent)
                        .accessibilityHidden(!isCurrent)
                }
            }
            .background(Theme.pageFill)
            .navigationTitle(selectedTool.name)
            .navigationSubtitle(selectedTool.subtitle)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    let isFavorite = library.isFavorite(selectedTool.id)
                    Button { library.toggleFavorite(selectedTool.id) } label: {
                        Label(isFavorite ? "取消收藏" : "收藏", systemImage: isFavorite ? "star.fill" : "star")
                            .foregroundStyle(isFavorite ? .yellow : .secondary)
                    }
                    .help(isFavorite ? "取消收藏（⌘D）" : "收藏到侧栏顶部（⌘D）")
                }
            }
        } else {
            ContentUnavailableView(
                "未选择工具",
                systemImage: "wrench.and.screwdriver",
                description: Text("从左侧列表选择一个工具")
            )
        }
    }
}
