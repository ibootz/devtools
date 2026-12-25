import SwiftUI

/// 工具分类（侧栏分组用）。
enum ToolCategory: String, CaseIterable, Identifiable {
    case inspector = "检查"
    case formatter = "格式化"
    case encoder = "编码"
    case converter = "转换"
    case generator = "生成"

    var id: String { rawValue }
}

/// 一个工具的全部元数据 + 视图工厂。
struct Tool: Identifiable {
    let id: String
    let name: String
    let subtitle: String
    let icon: String
    let category: ToolCategory
    let keywords: [String]
    let makeBody: @MainActor () -> AnyView

    init<Body: View>(
        id: String,
        name: String,
        subtitle: String,
        icon: String,
        category: ToolCategory,
        keywords: [String] = [],
        @ViewBuilder body: @escaping @MainActor () -> Body
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.icon = icon
        self.category = category
        self.keywords = keywords
        self.makeBody = { AnyView(body()) }
    }
}
