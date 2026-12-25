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
            inputTitle: "Input cURL",
            inputPlaceholder: "curl -X POST 'https://api.example.com/items' -H 'Content-Type: application/json' -d '{\"name\":\"demo\"}'",
            inputMinHeight: 180,
            outputTitle: "Output",
            outputPlaceholder: "代码输出",
            outputMinHeight: 240
        ) { input in
            try CurlToCodeLogic.convert(input, to: language)
        } options: {
            HStack(spacing: 8) {
                Spacer()
                Picker("目标语言", selection: $language) {
                    ForEach(CurlTargetLanguage.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .frame(maxWidth: 220)
            }
        }
    }
}
