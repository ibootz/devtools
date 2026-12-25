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
    @State private var options = CSV2JSONLogic.Options(
        delimiter: ",",
        hasHeader: true,
        inferTypes: false,
        prettyPrinted: true
    )

    var body: some View {
        TextConversionView(
            inputTitle: "CSV",
            inputPlaceholder: "name,age\nAlice,30\nBob,25",
            outputTitle: "JSON",
            settings: options
        ) { input, options in
            try CSV2JSONLogic.convert(input, options: options)
        } options: {
            OptionField("分隔符") {
                Picker("分隔符", selection: $options.delimiter) {
                    Text("逗号 (,)").tag(",")
                    Text("分号 (;)").tag(";")
                    Text("制表符 (Tab)").tag("\t")
                    Text("竖线 (|)").tag("|")
                }
            }
            Toggle("首行作为表头", isOn: $options.hasHeader)
            Toggle("推断类型", isOn: $options.inferTypes)
                .help("把 true/false、null 与合法 JSON 数字转换为对应 JSON 类型")
            Toggle("美化输出", isOn: $options.prettyPrinted)
        }
    }
}
