import SwiftUI

enum CurlToCodeTool {
    static let tool = Tool(
        id: "curl2code",
        name: "cURL 转代码",
        subtitle: "将 cURL 命令转换为各语言的 HTTP 请求代码",
        icon: "terminal",
        category: .converter,
        keywords: ["cURL", "Code", "HTTP"]
    ) {
        CurlToCodeView()
    }
}

struct CurlToCodeView: View {
    @State private var language: CurlTargetLanguage = .swift

    var body: some View {
        TextConversionView(
            inputTitle: "cURL 命令",
            inputPlaceholder: "curl -X POST 'https://api.example.com/items' -H 'Content-Type: application/json' -d '{\"name\":\"demo\"}'",
            outputTitle: "代码",
            settings: language
        ) { input, options in
            try CurlToCodeLogic.convert(input, to: options)
        } options: {
            OptionField("目标语言") {
                Picker("目标语言", selection: $language) {
                    ForEach(CurlTargetLanguage.allCases) { Text($0.title).tag($0) }
                }
            }
        }
    }
}
