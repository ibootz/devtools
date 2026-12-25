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
    @State private var options = PHP2JSONLogic.Options(prettyPrinted: true)

    var body: some View {
        TextConversionView(
            inputTitle: "PHP",
            inputPlaceholder: "['name' => 'Alice', 'age' => 30]",
            outputTitle: "JSON",
            settings: options
        ) { input, options in
            try PHP2JSONLogic.convert(input, options: options)
        } options: {
            Toggle("美化输出", isOn: $options.prettyPrinted)
            HintText("支持 [] 与 array()、注释、尾随逗号，以及可选的 <?php 与 ?> 包裹")
        }
    }
}
