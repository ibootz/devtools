import SwiftUI

enum UnixTimeTool {
    static let tool = Tool(
        id: "unixtime",
        name: "Unix 时间戳转换",
        subtitle: "Unix 时间戳与日期互转，支持秒、毫秒、ISO 8601 与四则运算",
        icon: "clock",
        category: .inspector,
        keywords: ["Unix", "Timestamp", "Epoch", "时间", "时间戳", "ISO 8601"]
    ) {
        UnixTimeView()
    }
}
