import SwiftUI

enum PHP2JSONTool {
    static let tool = Tool(
        id: "php2json",
        name: "PHP 转 JSON",
        subtitle: "将 PHP 对象/数组转换为 JSON",
        icon: "chevron.left.forwardslash.chevron.right",
        category: .converter,
        keywords: ["PHP", "JSON", "转换"]
    ) {
        PHP2JSONView()
    }
}

struct PHP2JSONView: View {
    @State private var input = ""
    @State private var prettyPrinted = true

    private var conversion: (output: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", nil)
        }
        do {
            let text = try PHP2JSONLogic.convert(
                input,
                options: PHP2JSONLogic.Options(prettyPrinted: prettyPrinted)
            )
            return (text, nil)
        } catch {
            return ("", error.localizedDescription)
        }
    }

    var body: some View {
        let result = conversion
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle("PHP 输入")
            MonospaceTextEditor(
                placeholder: "粘贴 PHP 数组/对象字面量，例如 ['name' => 'Alice', 'age' => 30] 或 array(...)",
                text: $input,
                minHeight: 160
            )

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                CopyButton(text: result.output, title: "Copy JSON")
            }

            HStack(spacing: 16) {
                Toggle("美化输出", isOn: $prettyPrinted)
                    .toggleStyle(.checkbox)
            }
            .font(.callout)

            Text("支持 [] 与 array()、单/双引号字符串、true/false/null、数字、尾随逗号、注释，以及可选的 <?php 与 ?> 包裹。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let error = result.error {
                ErrorBanner(message: error)
            }

            ToolSectionTitle("JSON 输出")
            OutputBox(text: result.output, minHeight: 160, placeholder: "转换结果")
        }
    }
}
