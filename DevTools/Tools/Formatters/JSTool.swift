import SwiftUI

enum JSTool {
    static let tool = Tool(
        id: "jsformatter",
        name: "JavaScript 美化/压缩",
        subtitle: "美化或压缩 JavaScript 源码",
        icon: "curlybraces.square",
        category: .formatter,
        keywords: ["JavaScript", "JS", "Beautify", "Minify"]
    ) {
        JSView()
    }
}

struct JSView: View {
    var body: some View {
        FormatterToolView(
            inputPlaceholder: "粘贴 JavaScript 源码…",
            outputPlaceholder: "格式化后的 JavaScript 输出",
            beautify: { input, options in try JSLogic.beautify(input, options: options) },
            minify: { input in try JSLogic.minify(input) }
        )
    }
}
