import SwiftUI

enum PHP2JSONTool {
    static let tool = Tool(
        id: "php2json",
        name: "PHP 转 JSON",
        subtitle: "将 PHP 对象/数组转换为 JSON",
        icon: "chevron.left.forwardslash.chevron.right",
        category: .converter,
        keywords: ["PHP", "JSON", "转换"]
    ) {
        PHP2JSONView()
    }
}

struct PHP2JSONView: View {
    @State private var prettyPrinted = true

    var body: some View {
        TextConversionView(
            inputTitle: "PHP 输入",
            inputPlaceholder: "粘贴 PHP 数组/对象字面量，例如 ['name' => 'Alice', 'age' => 30] 或 array(...)",
            outputTitle: "JSON 输出",
            outputPlaceholder: "转换结果",
            copyTitle: "Copy JSON"
        ) { input in
            try PHP2JSONLogic.convert(
                input,
                options: PHP2JSONLogic.Options(prettyPrinted: prettyPrinted)
            )
        } options: {
            HStack(spacing: 16) {
                Toggle("美化输出", isOn: $prettyPrinted)
                    .toggleStyle(.checkbox)
            }
            .font(.callout)

            Text("支持 [] 与 array()、单/双引号字符串、true/false/null、数字、尾随逗号、注释，以及可选的 <?php 与 ?> 包裹。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
