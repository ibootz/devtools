import SwiftUI

enum ERBTool {
    static let tool = Tool(
        id: "erbformatter",
        name: "ERB 美化/压缩",
        subtitle: "美化或压缩 ERB 模板源码",
        icon: "doc.text",
        category: .formatter,
        keywords: ["ERB", "Ruby", "Beautify", "Minify"]
    ) {
        ERBView()
    }
}

struct ERBView: View {
    var body: some View {
        FormatterToolView(
            inputPlaceholder: "粘贴 ERB 模板源码…",
            outputPlaceholder: "格式化后的 ERB 输出",
            beautify: { input, options in try ERBLogic.beautify(input, options: options) },
            minify: { input in try ERBLogic.minify(input) }
        )
    }
}
