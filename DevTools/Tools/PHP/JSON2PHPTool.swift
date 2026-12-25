import SwiftUI

enum JSON2PHPTool {
    static let tool = Tool(
        id: "json2php",
        name: "JSON 转 PHP",
        subtitle: "将 JSON 转换为 PHP 对象/数组语法",
        icon: "chevron.left.forwardslash.chevron.right",
        category: .converter,
        keywords: ["JSON", "PHP", "转换"]
    ) {
        JSON2PHPView()
    }
}

struct JSON2PHPView: View {
    @State private var options = JSON2PHPLogic.Options(useShortArray: true, prettyPrinted: true)

    var body: some View {
        TextConversionView(
            inputTitle: "JSON",
            inputPlaceholder: "{\"name\": \"Alice\", \"age\": 30, \"tags\": [\"a\", \"b\"]}",
            outputTitle: "PHP",
            settings: options
        ) { input, options in
            try JSON2PHPLogic.convert(input, options: options)
        } options: {
            Toggle("短数组语法 []（关闭则用 array()）", isOn: $options.useShortArray)
            Toggle("美化输出", isOn: $options.prettyPrinted)
        }
    }
}
