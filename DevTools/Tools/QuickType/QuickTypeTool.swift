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
    @State private var language: QuickTypeLanguage = .typescript
    @State private var rootName = "Root"

    var body: some View {
        TextConversionView(
            inputTitle: "Input JSON",
            inputPlaceholder: "{\n  \"id\": 1,\n  \"name\": \"Alice\",\n  \"tags\": [\"swift\", \"macOS\"]\n}",
            inputMinHeight: 180,
            outputTitle: "Output",
            outputPlaceholder: "类型定义输出",
            outputMinHeight: 240
        ) { input in
            try QuickTypeLogic.convert(
                input,
                options: QuickTypeOptions(rootName: rootName, language: language)
            )
        } options: {
            HStack(spacing: 8) {
                Spacer()
                Text("根类型名")
                    .foregroundStyle(.secondary)
                TextField("Root", text: $rootName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                Picker("目标语言", selection: $language) {
                    ForEach(QuickTypeLanguage.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .frame(maxWidth: 200)
            }
        }
    }
}
