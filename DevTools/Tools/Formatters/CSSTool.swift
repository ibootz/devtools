import SwiftUI

enum CSSTool {
    static let tool = Tool(
        id: "cssformatter",
        name: "CSS 美化/压缩",
        subtitle: "美化或压缩 CSS 源码",
        icon: "paintbrush",
        category: .formatter,
        keywords: ["CSS", "Beautify", "Minify"]
    ) {
        CSSView()
    }
}

struct CSSView: View {
    var body: some View {
        FormatterToolView(
            inputPlaceholder: "粘贴 CSS 源码…",
            outputPlaceholder: "格式化后的 CSS 输出",
            beautify: { input, options in try CSSLogic.beautify(input, options: options) },
            minify: { input in try CSSLogic.minify(input) }
        )
    }
}
