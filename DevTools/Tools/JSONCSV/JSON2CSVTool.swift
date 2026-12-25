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
    @State private var delimiter = ","
    @State private var includeHeader = true

    var body: some View {
        TextConversionView(
            inputTitle: "JSON 输入",
            inputPlaceholder: "粘贴 JSON 数组，例如 [{\"name\":\"Alice\",\"age\":30}]",
            outputTitle: "CSV 输出",
            outputPlaceholder: "转换结果",
            copyTitle: "Copy CSV"
        ) { input in
            try JSON2CSVLogic.convert(
                input,
                options: JSON2CSVLogic.Options(delimiter: delimiter, includeHeader: includeHeader)
            )
        } options: {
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
        }
    }
}
