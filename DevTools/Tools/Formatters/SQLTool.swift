import SwiftUI

enum SQLTool {
    static let tool = Tool(
        id: "sqlformatter",
        name: "SQL 格式化",
        subtitle: "格式化 SQL 查询语句",
        icon: "tablecells",
        category: .formatter,
        keywords: ["SQL", "Format", "数据库"]
    ) {
        SQLView()
    }
}

struct SQLView: View {
    var body: some View {
        FormatterToolView(
            inputPlaceholder: "粘贴 SQL 语句…",
            outputPlaceholder: "格式化后的 SQL 输出",
            beautify: { input, options in try SQLLogic.beautify(input, options: options) },
            minify: { input in try SQLLogic.minify(input) }
        )
    }
}
