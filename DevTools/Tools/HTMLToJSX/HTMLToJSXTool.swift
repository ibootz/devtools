import SwiftUI

enum HTMLToJSXTool {
    static let tool = Tool(
        id: "html2jsx",
        name: "HTML 转 JSX",
        subtitle: "将 HTML 转换为 React JSX",
        icon: "atom",
        category: .converter,
        keywords: ["HTML", "JSX", "React"]
    ) {
        HTMLToJSXView()
    }
}

struct HTMLToJSXView: View {
    @State private var indent = "  "

    var body: some View {
        TextConversionView(
            inputTitle: "Input HTML",
            inputPlaceholder: "<div class=\"container\" style=\"color: red\">Hello</div>",
            inputMinHeight: 180,
            outputTitle: "Output JSX",
            outputPlaceholder: "JSX 输出",
            outputMinHeight: 200
        ) { input in
            try HTMLToJSXLogic.convert(input, options: HTMLToJSXOptions(indent: indent))
        } options: {
            HStack(spacing: 8) {
                Spacer()
                Picker("缩进", selection: $indent) {
                    Text("2 空格").tag("  ")
                    Text("4 空格").tag("    ")
                    Text("Tab").tag("\t")
                }
                .frame(maxWidth: 220)
            }
        }
    }
}
