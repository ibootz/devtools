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

    private var conversions: [CaseConversion] {
        StringCaseConverterLogic.convertAll(input)
    }

    private var isEmptyInput: Bool {
        input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ToolSectionTitle("Input")
            MonospaceTextEditor(
                placeholder: "输入或粘贴字符串，例如 HTTPServerResponse 2",
                text: $input,
                minHeight: 100
            )

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
            }

            if isEmptyInput {
                Text("输入任意大小写混合文本，实时转换为 14 种命名风格。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ToolSectionTitle("Results")
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(conversions) { item in
                        GridRow(alignment: .firstTextBaseline) {
                            Text(item.title)
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                            Text(item.value.isEmpty ? " " : item.value)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                            CopyButton(text: item.value)
                        }
                    }
                }
            }
        }
    }
}
