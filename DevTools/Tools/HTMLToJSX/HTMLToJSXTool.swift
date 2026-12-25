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
    @State private var indent = FormatterIndent.twoSpaces

    var body: some View {
        TextConversionView(
            inputTitle: "HTML",
            inputPlaceholder: "<div class=\"container\" style=\"color: red\">Hello</div>",
            outputTitle: "JSX",
            settings: indent
        ) { input, options in
            try HTMLToJSXLogic.convert(input, options: HTMLToJSXOptions(indent: options.unit))
        } options: {
            IndentPicker(selection: $indent)
        }
    }
}
