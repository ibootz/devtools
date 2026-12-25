import SwiftUI

enum YAMLToJSONTool {
    static let tool = Tool(
        id: "yaml2json",
        name: "YAML 转 JSON",
        subtitle: "将 YAML 字符串转换为 JSON",
        icon: "arrow.triangle.2.circlepath",
        category: .converter,
        keywords: ["YAML", "JSON", "转换"]
    ) {
        YAMLToJSONView()
    }
}

struct YAMLToJSONView: View {
    @State private var indentation: JSONFormatterLogic.IndentStyle = .twoSpaces

    var body: some View {
        TextConversionView(
            inputTitle: "YAML",
            inputPlaceholder: "name: DevTools\nversion: 1",
            outputTitle: "JSON",
            settings: indentation
        ) { input, options in
            try YAMLToJSONLogic.convert(input, indentation: options)
        } options: {
            OptionField("缩进") {
                Picker("缩进", selection: $indentation) {
                    ForEach(JSONFormatterLogic.IndentStyle.allCases) { Text($0.title).tag($0) }
                }
            }
            HintText("支持映射、序列、行内 {} []、引号字符串、注释与 | > 块标量")
        }
    }
}
