import SwiftUI

enum CSV2JSONTool {
    static let tool = Tool(
        id: "csv2json",
        name: "CSV 转 JSON",
        subtitle: "将 CSV 文本转换为 JSON",
        icon: "tablecells",
        category: .converter,
        keywords: ["CSV", "JSON", "转换"]
    ) {
        CSV2JSONView()
    }
}

struct CSV2JSONView: View {
    @State private var input = ""
    @State private var delimiter = ","
    @State private var hasHeader = true
    @State private var inferTypes = false
    @State private var prettyPrinted = true

    private var conversion: (output: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", nil)
        }
        do {
            let text = try CSV2JSONLogic.convert(
                input,
                options: CSV2JSONLogic.Options(
                    delimiter: delimiter,
                    hasHeader: hasHeader,
                    inferTypes: inferTypes,
                    prettyPrinted: prettyPrinted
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
            ToolSectionTitle("CSV 输入")
            MonospaceTextEditor(
                placeholder: "粘贴 CSV 文本，例如 name,age\nAlice,30\nBob,25",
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
                Picker("分隔符", selection: $delimiter) {
                    Text("逗号 (,)").tag(",")
                    Text("分号 (;)").tag(";")
                    Text("制表符 (Tab)").tag("\t")
                    Text("竖线 (|)").tag("|")
                }
                .frame(maxWidth: 220)

                Toggle("首行作为表头", isOn: $hasHeader)
                    .toggleStyle(.checkbox)

                Toggle("推断类型", isOn: $inferTypes)
                    .toggleStyle(.checkbox)
                    .help("把 true/false、null 与合法 JSON 数字转换为对应 JSON 类型")

                Toggle("美化输出", isOn: $prettyPrinted)
                    .toggleStyle(.checkbox)
            }
            .font(.callout)

            if let error = result.error {
                ErrorBanner(message: error)
            }

            ToolSectionTitle("JSON 输出")
            OutputBox(text: result.output, minHeight: 160, placeholder: "转换结果")
        }
    }
}
