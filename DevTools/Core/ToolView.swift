import SwiftUI

/// 工具内容的统一外壳：内容至少填满窗口高度，放不下时滚动。
struct ToolView: View {
    let tool: Tool

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                tool.makeBody()
                    .padding(Theme.Spacing.page)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .environment(\.toolContentWidth, proxy.size.width - 2 * Theme.Spacing.page)
        }
    }
}
