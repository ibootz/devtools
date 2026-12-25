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
    @State private var options = JSON2CSVLogic.Options(delimiter: ",", includeHeader: true)

    var body: some View {
        TextConversionView(
            inputTitle: "JSON",
            inputPlaceholder: "[{\"name\":\"Alice\",\"age\":30}]",
            outputTitle: "CSV",
            settings: options
        ) { input, options in
            try JSON2CSVLogic.convert(input, options: options)
        } options: {
            OptionField("分隔符") {
                Picker("分隔符", selection: $options.delimiter) {
                    Text("逗号 (,)").tag(",")
                    Text("分号 (;)").tag(";")
                    Text("制表符 (Tab)").tag("\t")
                    Text("竖线 (|)").tag("|")
                }
            }
            Toggle("包含表头", isOn: $options.includeHeader)
        }
    }
}
