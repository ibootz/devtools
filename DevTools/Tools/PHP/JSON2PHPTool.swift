import SwiftUI

enum JSON2PHPTool {
    static let tool = Tool(
        id: "json2php",
        name: "JSON 转 PHP",
        subtitle: "将 JSON 转换为 PHP 对象/数组语法",
        icon: "chevron.left.forwardslash.chevron.right",
        category: .converter,
        keywords: ["JSON", "PHP", "转换"]
    ) {
        JSON2PHPView()
    }
}

struct JSON2PHPView: View {
    @State private var input = ""
    @State private var useShortArray = true
    @State private var prettyPrinted = true

    private var conversion: (output: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", nil)
        }
        do {
            let text = try JSON2PHPLogic.convert(
                input,
                options: JSON2PHPLogic.Options(useShortArray: useShortArray, prettyPrinted: prettyPrinted)
            )
            return (text, nil)
        } catch {
            return ("", error.localizedDescription)
        }
    }

    var body: some View {
        let result = conversion
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle("JSON 输入")
            MonospaceTextEditor(
                placeholder: "粘贴 JSON，例如 {\"name\": \"Alice\", \"age\": 30, \"tags\": [\"a\", \"b\"]}",
                text: $input,
                minHeight: 160
            )

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                CopyButton(text: result.output, title: "Copy PHP")
            }

            HStack(spacing: 16) {
                Toggle("短数组语法 []（关闭则用 array()）", isOn: $useShortArray)
                    .toggleStyle(.checkbox)

                Toggle("美化输出", isOn: $prettyPrinted)
                    .toggleStyle(.checkbox)
            }
            .font(.callout)

            if let error = result.error {
                ErrorBanner(message: error)
            }

            ToolSectionTitle("PHP 输出")
            OutputBox(text: result.output, minHeight: 160, placeholder: "转换结果")
        }
    }
}
