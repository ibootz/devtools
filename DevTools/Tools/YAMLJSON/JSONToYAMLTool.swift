import SwiftUI

enum JSONToYAMLTool {
    static let tool = Tool(
        id: "json2yaml",
        name: "JSON 转 YAML",
        subtitle: "将 JSON 字符串转换为 YAML",
        icon: "arrow.triangle.2.circlepath",
        category: .converter,
        keywords: ["JSON", "YAML", "转换"]
    ) {
        JSONToYAMLView()
    }
}

struct JSONToYAMLView: View {
    var body: some View {
        TextConversionView(
            inputTitle: "JSON",
            inputPlaceholder: "{\"name\": \"DevTools\", \"version\": 1}",
            outputTitle: "YAML",
            settings: 0
        ) { input, _ in
            try JSONToYAMLLogic.convert(input)
        } options: {
            HintText("输出为块风格 YAML（2 空格缩进），含特殊字符的字符串会自动加双引号")
        }
    }
}
