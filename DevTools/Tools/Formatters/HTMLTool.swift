import SwiftUI

enum HTMLTool {
    static let tool = Tool(
        id: "htmlformatter",
        name: "HTML 美化/压缩",
        subtitle: "美化或压缩 HTML 源码",
        icon: "chevron.left.forwardslash.chevron.right",
        category: .formatter,
        keywords: ["HTML", "Beautify", "Minify"]
    ) {
        HTMLView()
    }
}

struct HTMLView: View {
    var body: some View {
        FormatterToolView(
            inputPlaceholder: "粘贴 HTML 源码…",
            outputPlaceholder: "格式化后的 HTML 输出",
            beautify: { input, options in try HTMLLogic.beautify(input, options: options) },
            minify: { input in try HTMLLogic.minify(input) }
        )
    }
}
