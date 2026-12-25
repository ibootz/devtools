import SwiftUI

enum XMLTool {
    static let tool = Tool(
        id: "xmlformatter",
        name: "XML 美化/压缩",
        subtitle: "美化或压缩 XML 源码",
        icon: "chevron.left.slash.chevron.right",
        category: .formatter,
        keywords: ["XML", "Beautify", "Minify"]
    ) {
        XMLView()
    }
}

struct XMLView: View {
    var body: some View {
        FormatterToolView(
            inputPlaceholder: "粘贴 XML 源码…",
            outputPlaceholder: "格式化后的 XML 输出",
            beautify: { input, options in try XMLLogic.beautify(input, options: options) },
            minify: { input in try XMLLogic.minify(input) }
        )
    }
}
