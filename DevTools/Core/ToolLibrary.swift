import Foundation
import Observation

/// 用户与工具列表的交互状态：当前工具、收藏、折叠的分组；跨启动保留。
///
/// 只存工具 id，不存任何输入内容。
@MainActor
@Observable
final class ToolLibrary {
    private enum Key {
        static let selection = "library.selection"
        static let favorites = "library.favorites"
        static let collapsed = "library.collapsed"
    }

    /// 保持存活的工具数上限：切回来时输入仍在，又不会无限占用内存。
    static let aliveLimit = 6

    var selection: Tool.ID? {
        didSet {
            guard selection != oldValue else { return }
            defaults.set(selection, forKey: Key.selection)
            touch(selection)
        }
    }
    private(set) var favorites: [Tool.ID]
    private(set) var collapsed: Set<String>
    /// 最近打开的工具，最新在前，不超过 `aliveLimit` 个。
    private(set) var alive: [Tool.ID] = []

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, registry: ToolRegistry? = nil) {
        let registry = registry ?? .shared
        self.defaults = defaults
        // 已下线的工具 id 直接丢弃。
        favorites = (defaults.stringArray(forKey: Key.favorites) ?? []).filter { registry.tool(withID: $0) != nil }
        collapsed = Set(defaults.stringArray(forKey: Key.collapsed) ?? [])
        let last = defaults.string(forKey: Key.selection)
        selection = registry.tool(withID: last)?.id ?? registry.tools.first?.id
        touch(selection)
    }

    func isFavorite(_ id: Tool.ID) -> Bool { favorites.contains(id) }

    func toggleFavorite(_ id: Tool.ID) {
        if let index = favorites.firstIndex(of: id) {
            favorites.remove(at: index)
        } else {
            favorites.append(id)
        }
        defaults.set(favorites, forKey: Key.favorites)
    }

    func isExpanded(_ section: String) -> Bool { !collapsed.contains(section) }

    func setExpanded(_ section: String, _ expanded: Bool) {
        if expanded { collapsed.remove(section) } else { collapsed.insert(section) }
        defaults.set(collapsed.sorted(), forKey: Key.collapsed)
    }

    private func touch(_ id: Tool.ID?) {
        guard let id else { return }
        alive.removeAll { $0 == id }
        alive.insert(id, at: 0)
        if alive.count > Self.aliveLimit { alive.removeLast(alive.count - Self.aliveLimit) }
    }
}
