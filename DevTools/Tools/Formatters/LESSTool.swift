import SwiftUI

enum LESSTool {
    static let tool = Tool(
        id: "lessformatter",
        name: "LESS 美化/压缩",
        subtitle: "美化或压缩 LESS 样式源码",
        icon: "paintbrush.pointed",
        category: .formatter,
        keywords: ["LESS", "CSS", "Beautify", "Minify"]
    ) {
        LESSView()
    }
}

struct LESSView: View {
    var body: some View {
        FormatterToolView(
            inputPlaceholder: "粘贴 LESS 源码…",
            outputPlaceholder: "格式化后的 LESS 输出",
            beautify: { input, options in try LESSLogic.beautify(input, options: options) },
            minify: { input in try LESSLogic.minify(input) }
        )
    }
}
