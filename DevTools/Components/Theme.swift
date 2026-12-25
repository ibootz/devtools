import SwiftUI

/// 全应用统一的尺寸与颜色。工具视图不写裸数值，统一从这里取。
enum Theme {
    enum Spacing {
        static let tight: CGFloat = 6
        static let small: CGFloat = 8
        static let regular: CGFloat = 12
        static let page: CGFloat = 20
    }

    static let radius: CGFloat = 10
    static let controlRadius: CGFloat = 6
    /// 达到此宽度时输入与输出左右并排，否则上下堆叠。
    static let sideBySideWidth: CGFloat = 720
    /// 单个代码面板的默认最小高度。
    static let panelMinHeight: CGFloat = 200

    static let hairline = Color(nsColor: .separatorColor)
    /// 页面底色略深于面板，面板才有层次。
    static let pageFill = adaptive(light: 0.955, dark: 0.105)
    static let panelFill = adaptive(light: 1, dark: 0.15)
    static let headerFill = Color.primary.opacity(0.025)
    static let barFill = Color.primary.opacity(0.045)

    private static func adaptive(light: CGFloat, dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(white: isDark ? dark : light, alpha: 1)
        })
    }
}

extension ToolCategory {
    /// 分类主题色，用于侧栏图标与页头。
    var tint: Color {
        switch self {
        case .inspector: return .blue
        case .formatter: return .purple
        case .encoder: return .orange
        case .converter: return .teal
        case .generator: return .pink
        }
    }
}

extension EnvironmentValues {
    /// 工具内容区的可用宽度，由 `ToolView` 写入。
    @Entry var toolContentWidth: CGFloat = 900
}

/// 圆角图标块：分类色渐变底 + 白色符号。
struct ToolIconTile: View {
    let tool: Tool
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: tool.icon)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tool.category.tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .accessibilityHidden(true)
    }
}
