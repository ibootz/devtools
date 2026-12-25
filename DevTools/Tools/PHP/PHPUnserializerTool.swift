import SwiftUI

enum PHPUnserializerTool {
    static let tool = Tool(
        id: "phpunserializer",
        name: "PHP 反序列化",
        subtitle: "将 PHP serialize 字符串还原为 JSON 结构",
        icon: "tray.and.arrow.down",
        category: .converter,
        keywords: ["PHP", "Unserialize", "反序列化"]
    ) {
        PHPUnserializerView()
    }
}

struct PHPUnserializerView: View {
    @State private var input = ""
    @State private var prettyPrinted = true
    @State private var includeClassName = false

    private var conversion: (output: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", nil)
        }
        do {
            let text = try PHPUnserializerLogic.convert(
                input,
                options: PHPUnserializerLogic.Options(
                    prettyPrinted: prettyPrinted,
                    includeClassName: includeClassName
                )
            )
            return (text, nil)
        } catch {
            return ("", error.localizedDescription)
        }
    }

    var body: some View {
        let result = conversion
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle("PHP serialize 输入")
            MonospaceTextEditor(
                placeholder: "粘贴 serialize 字符串，例如 a:2:{s:4:\"name\";s:6:\"张三\";s:3:\"age\";i:30;}",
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

                Toggle("在对象中保留类名（__class）", isOn: $includeClassName)
                    .toggleStyle(.checkbox)
            }
            .font(.callout)

            Text("支持 N; b:; i:; d:; s:<字节长度>:\"...\"; a:...; O:...;，错误信息带偏移。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let error = result.error {
                ErrorBanner(message: error)
            }

            ToolSectionTitle("JSON 输出")
            OutputBox(text: result.output, minHeight: 160, placeholder: "反序列化结果")
        }
    }
}
