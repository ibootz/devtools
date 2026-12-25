import SwiftUI

enum StringCaseConverterTool {
    static let tool = Tool(
        id: "stringcaseconverter",
        name: "字符串命名转换",
        subtitle: "在 camelCase、PascalCase、snake_case、kebab-case 等之间转换",
        icon: "textformat",
        category: .converter,
        keywords: ["Case", "camelCase", "snake_case", "命名"]
    ) {
        StringCaseConverterView()
    }
}

struct StringCaseConverterView: View {
    @State private var input = ""
    @State private var results = BackgroundValue<[CaseConversion]>([])

    var body: some View {
        ToolSplit {
            CodeInput("文本", text: $input, placeholder: "HTTPServerResponse 2")
            ResultPanel(
                title: "命名风格",
                items: results.value.map { ResultItem($0.title, $0.value) },
                emptyText: "输入任意大小写混合的文本，实时转换为各种命名风格",
                emptyImage: "textformat"
            )
        }
        .onChange(of: input) {
            results.update(size: input.utf8.count) { [input] in
                input.allSatisfy(\.isWhitespace) ? [] : StringCaseConverterLogic.convertAll(input)
            }
        }
    }
}
