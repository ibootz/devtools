import SwiftUI

enum JSON2CSVTool {
    static let tool = Tool(
        id: "json2csv",
        name: "JSON 转 CSV",
        subtitle: "将 JSON 数组转换为 CSV",
        icon: "tablecells",
        category: .converter,
        keywords: ["JSON", "CSV", "转换"]
    ) {
        JSON2CSVView()
    }
}

struct JSON2CSVView: View {
    @State private var input = ""
    @State private var delimiter = ","
    @State private var includeHeader = true

    private var conversion: (output: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", nil)
        }
        do {
            let text = try JSON2CSVLogic.convert(
                input,
                options: JSON2CSVLogic.Options(delimiter: delimiter, includeHeader: includeHeader)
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
                placeholder: "粘贴 JSON 数组，例如 [{\"name\":\"Alice\",\"age\":30}]",
                text: $input,
                minHeight: 160
            )

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                CopyButton(text: result.output, title: "Copy CSV")
            }

            HStack(spacing: 16) {
                Picker("分隔符", selection: $delimiter) {
                    Text("逗号 (,)").tag(",")
                    Text("分号 (;)").tag(";")
                    Text("制表符 (Tab)").tag("\t")
                    Text("竖线 (|)").tag("|")
                }
                .frame(maxWidth: 220)

                Toggle("包含表头", isOn: $includeHeader)
                    .toggleStyle(.checkbox)
            }
            .font(.callout)

            if let error = result.error {
                ErrorBanner(message: error)
            }

            ToolSectionTitle("CSV 输出")
            OutputBox(text: result.output, minHeight: 160, placeholder: "转换结果")
        }
    }
}
