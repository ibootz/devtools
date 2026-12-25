import SwiftUI

enum PHPSerializerTool {
    static let tool = Tool(
        id: "phpserializer",
        name: "PHP 序列化",
        subtitle: "将 JSON 数据序列化为 PHP serialize 字符串",
        icon: "square.stack.3d.up",
        category: .converter,
        keywords: ["PHP", "Serialize", "序列化"]
    ) {
        PHPSerializerView()
    }
}

struct PHPSerializerView: View {
    @State private var input = ""
    @State private var objectsAsStdClass = false

    private var conversion: (output: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", nil)
        }
        do {
            let text = try PHPSerializerLogic.serialize(
                input,
                options: PHPSerializerLogic.Options(objectsAsStdClass: objectsAsStdClass)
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
                placeholder: "粘贴 JSON，例如 {\"name\":\"张三\",\"age\":30,\"tags\":[\"a\",\"b\"]}",
                text: $input,
                minHeight: 160
            )

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                CopyButton(text: result.output, title: "Copy Serialized")
            }

            HStack(spacing: 16) {
                Toggle("JSON 对象序列化为 stdClass（O: 格式）", isOn: $objectsAsStdClass)
                    .toggleStyle(.checkbox)
            }
            .font(.callout)

            Text("数组输出 a:<个数>:{...}；字符串长度按 UTF-8 字节数计算。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let error = result.error {
                ErrorBanner(message: error)
            }

            ToolSectionTitle("PHP serialize 输出")
            OutputBox(text: result.output, minHeight: 160, placeholder: "序列化结果")
        }
    }
}
