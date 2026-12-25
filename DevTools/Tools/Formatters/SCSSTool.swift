import SwiftUI

enum SCSSTool {
    static let tool = Tool(
        id: "scssformatter",
        name: "SCSS 美化/压缩",
        subtitle: "美化或压缩 SCSS 样式源码",
        icon: "paintbrush.pointed.fill",
        category: .formatter,
        keywords: ["SCSS", "Sass", "Beautify", "Minify"]
    ) {
        SCSSView()
    }
}

struct SCSSView: View {
    var body: some View {
        FormatterToolView(
            inputPlaceholder: "粘贴 SCSS 源码…",
            outputPlaceholder: "格式化后的 SCSS 输出",
            beautify: { input, options in try SCSSLogic.beautify(input, options: options) },
            minify: { input in try SCSSLogic.minify(input) }
        )
    }
}
