import SwiftUI

enum CronParserTool {
    static let tool = Tool(
        id: "cronparser",
        name: "Cron 表达式解析",
        subtitle: "解析 crontab 表达式并查看即将运行的时间",
        icon: "calendar.badge.clock",
        category: .inspector,
        keywords: ["Cron", "Crontab", "定时"]
    ) {
        CronParserView()
    }
}

struct CronParserView: View {
    @State private var expression = "*/5 * * * *"
    @State private var timeZoneIdentifier = TimeZone.current.identifier
    @State private var count = 10

    private let examples = ["*/5 * * * *", "0 9 * * 1-5", "0 0 1 * *", "@daily", "@hourly"]

    private func evaluate() -> (parsed: CronExpression?, error: String?) {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, nil) }
        do {
            return (try CronParserLogic.parse(trimmed), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    var body: some View {
        let result = evaluate()
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            LineInput("Cron", text: $expression, placeholder: "*/5 * * * * 或 @daily")
            ExampleChips(examples: examples) { expression = $0 }
            OptionBar {
                OptionField("时区") { TimeZonePicker(selection: $timeZoneIdentifier) }
                NumberField("显示次数", value: $count, range: 1...20)
            }
            ToolSplit {
                ResultPanel(
                    title: "字段解析",
                    items: result.parsed.map(Self.fields) ?? [],
                    labelWidth: 70,
                    emptyText: "分(0-59) 时(0-23) 日(1-31) 月(1-12 或 JAN-DEC) 周(0-7 或 SUN-SAT)\n支持 *、*/n、a-b、a-b/n 与列表",
                    emptyImage: "calendar.badge.clock",
                    error: result.error
                )
                ResultPanel(
                    title: "接下来的执行时间",
                    items: result.parsed.map(occurrences) ?? [],
                    labelWidth: 40,
                    emptyText: result.parsed == nil ? "表达式有效后显示" : "未来 60 年内没有匹配的时间点",
                    emptyImage: "clock"
                )
            }
        }
    }

    private static func fields(of expression: CronExpression) -> [ResultItem] {
        func numbers(_ values: Set<Int>) -> String { values.sorted().map(String.init).joined(separator: ", ") }
        var items = [
            ResultItem("分", numbers(expression.minute)),
            ResultItem("时", numbers(expression.hour)),
            ResultItem("日", numbers(expression.dayOfMonth)),
            ResultItem("月", expression.month.sorted().map { CronParserLogic.monthName(for: $0) }.joined(separator: ", ")),
            ResultItem("周", expression.dayOfWeek.sorted().map { CronParserLogic.weekdayName(for: $0) }.joined(separator: ", ")),
            ResultItem("日与周", expression.usesDayOrSemantics ? "满足任一即执行（两者都有限制）" : "同时满足才执行"),
        ]
        if expression.raw.hasPrefix("@") { items.insert(ResultItem("宏展开", expression.expanded), at: 0) }
        return items
    }

    private func occurrences(of expression: CronExpression) -> [ResultItem] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm EEE"
        formatter.timeZone = calendar.timeZone
        return expression.nextOccurrences(from: Date(), count: count, calendar: calendar)
            .enumerated()
            .map { ResultItem("#\($0.offset + 1)", formatter.string(from: $0.element)) }
    }
}
