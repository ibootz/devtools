import SwiftUI

/// 右侧工具面板的统一外壳：标题 + 工具内容。
struct ToolView: View {
    let tool: Tool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tool.name)
                        .font(.largeTitle.bold())
                    Text(tool.subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                tool.makeBody()
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(tool.name)
    }
}
