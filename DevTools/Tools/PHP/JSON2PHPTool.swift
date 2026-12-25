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
    @State private var useShortArray = true
    @State private var prettyPrinted = true

    var body: some View {
        TextConversionView(
            inputTitle: "JSON 输入",
            inputPlaceholder: "粘贴 JSON，例如 {\"name\": \"Alice\", \"age\": 30, \"tags\": [\"a\", \"b\"]}",
            outputTitle: "PHP 输出",
            outputPlaceholder: "转换结果",
            copyTitle: "Copy PHP"
        ) { input in
            try JSON2PHPLogic.convert(
                input,
                options: JSON2PHPLogic.Options(useShortArray: useShortArray, prettyPrinted: prettyPrinted)
            )
        } options: {
            HStack(spacing: 16) {
                Toggle("短数组语法 []（关闭则用 array()）", isOn: $useShortArray)
                    .toggleStyle(.checkbox)

                Toggle("美化输出", isOn: $prettyPrinted)
                    .toggleStyle(.checkbox)
            }
            .font(.callout)
        }
    }
}
