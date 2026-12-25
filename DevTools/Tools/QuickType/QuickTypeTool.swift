import SwiftUI

enum QuickTypeTool {
    static let tool = Tool(
        id: "quicktype",
        name: "JSON 转代码",
        subtitle: "将 JSON 转换为多种语言的类型定义",
        icon: "chevron.left.forwardslash.chevron.right",
        category: .converter,
        keywords: ["JSON", "Code", "QuickType", "类型"]
    ) {
        QuickTypeView()
    }
}

struct QuickTypeView: View {
    @State private var options = QuickTypeOptions(rootName: "Root", language: .typescript)

    var body: some View {
        TextConversionView(
            inputTitle: "JSON",
            inputPlaceholder: "{\n  \"id\": 1,\n  \"name\": \"Alice\",\n  \"tags\": [\"swift\", \"macOS\"]\n}",
            outputTitle: "类型定义",
            settings: options
        ) { input, options in
            try QuickTypeLogic.convert(input, options: options)
        } options: {
            OptionField("目标语言") {
                Picker("目标语言", selection: $options.language) {
                    ForEach(QuickTypeLanguage.allCases) { Text($0.title).tag($0) }
                }
            }
            OptionField("根类型名") {
                TextField("Root", text: $options.rootName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
            }
        }
    }
}
