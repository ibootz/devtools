import SwiftUI

/// 侧栏：搜索框 + 收藏 + 按分类折叠的工具列表。
struct Sidebar: View {
    @Bindable var library: ToolLibrary
    /// 每次加一就把焦点移到搜索框（⌘K）。
    let searchRequest: Int

    @State private var query = ""
    @FocusState private var isSearching: Bool

    private struct Group: Identifiable {
        let title: String
        let tools: [Tool]
        var id: String { title }
    }

    private var isFiltering: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// 收藏的工具移到顶部，不在分类里重复出现；搜索时只按分类列结果。
    private var groups: [Group] {
        let categories = ToolRegistry.shared.groupedTools(matching: query)
        guard !isFiltering else {
            return categories.map { Group(title: $0.category.rawValue, tools: $0.tools) }
        }
        let favorites = library.favorites.compactMap(ToolRegistry.shared.tool(withID:))
        let rest = categories.map { group in
            Group(title: group.category.rawValue, tools: group.tools.filter { !library.isFavorite($0.id) })
        }
        return ([Group(title: "收藏", tools: favorites)] + rest).filter { !$0.tools.isEmpty }
    }

    var body: some View {
        let groups = groups
        ScrollViewReader { proxy in
            List(selection: $library.selection) {
                ForEach(groups) { group in
                    Section(isExpanded: expansion(of: group.title)) {
                        ForEach(group.tools) { row($0) }
                    } header: {
                        Text(group.title)
                    }
                }
            }
            .listStyle(.sidebar)
            .overlay {
                if groups.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                searchField(results: groups.flatMap(\.tools), proxy: proxy)
            }
            .onChange(of: searchRequest) { isSearching = true }
        }
    }

    private func row(_ tool: Tool) -> some View {
        Label {
            Text(tool.name).lineLimit(1)
        } icon: {
            ToolIconTile(tool: tool)
        }
        .tag(tool.id)
        .help(tool.subtitle)
        .contextMenu {
            Button(library.isFavorite(tool.id) ? "取消收藏" : "收藏") { library.toggleFavorite(tool.id) }
        }
    }

    private func searchField(results: [Tool], proxy: ScrollViewProxy) -> some View {
        HStack(spacing: Theme.Spacing.tight) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索工具", text: $query)
                .textFieldStyle(.plain)
                .focused($isSearching)
                .onSubmit {
                    // 已用方向键选中某项结果时保留它，否则打开第一项。
                    if isFiltering, !results.contains(where: { $0.id == library.selection }), let first = results.first {
                        library.selection = first.id
                    }
                    query = ""
                    isSearching = false
                }
                .onKeyPress(.downArrow) { move(1, in: results, proxy) }
                .onKeyPress(.upArrow) { move(-1, in: results, proxy) }
                .onExitCommand {
                    query = ""
                    isSearching = false
                }
            if query.isEmpty {
                Text("⌘K").font(.system(size: 10)).foregroundStyle(.tertiary)
            } else {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("清空搜索")
            }
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, Theme.Spacing.small)
        .frame(height: 28)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .padding(.horizontal, 10)
        .padding(.bottom, Theme.Spacing.small)
    }

    private func move(_ offset: Int, in tools: [Tool], _ proxy: ScrollViewProxy) -> KeyPress.Result {
        guard !tools.isEmpty else { return .ignored }
        let current = tools.firstIndex { $0.id == library.selection }
        let next = current.map { min(max($0 + offset, 0), tools.count - 1) } ?? 0
        library.selection = tools[next].id
        proxy.scrollTo(tools[next].id)
        return .handled
    }

    private func expansion(of section: String) -> Binding<Bool> {
        Binding(
            get: { isFiltering || library.isExpanded(section) },
            set: { if !isFiltering { library.setExpanded(section, $0) } }
        )
    }
}
