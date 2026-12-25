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
    @State private var expression: String = ""
    @State private var timeZoneIdentifier: String = TimeZone.current.identifier
    @State private var count: Int = 5

    private let examples = ["*/5 * * * *", "0 9 * * 1-5", "0 0 1 * *", "@daily", "@hourly"]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ToolSectionTitle("Cron Expression")
            TextField("例如 */5 * * * * 或 @daily", text: $expression)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            HStack(spacing: 8) {
                PasteButton(text: $expression)
                Button("Clear") { expression = "" }
                Spacer()
            }
            HStack(spacing: 8) {
                Text("示例：")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(examples, id: \.self) { example in
                    Button(example) { expression = example }
                        .font(.system(.caption, design: .monospaced))
                }
            }
            Text("字段顺序：分(0-59) 时(0-23) 日(1-31) 月(1-12 或 JAN-DEC) 周(0-7 或 SUN-SAT)；支持 *、*/n、a-b、a-b/n 与列表")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Text("时区")
                Picker("时区", selection: $timeZoneIdentifier) {
                    ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { identifier in
                        Text(identifier).tag(identifier)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 320)
                Stepper("显示数量：\(count)", value: $count, in: 1...20)
            }

            if let message = errorMessage {
                ErrorBanner(message: message)
            }

            if let parsed = parsedExpression {
                parsedSection(parsed)
                occurrencesSection(parsed)
            }
        }
    }

    // MARK: - 计算结果

    private var parseResult: Result<CronExpression, CronParserError>? {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            return .success(try CronParserLogic.parse(trimmed))
        } catch let error as CronParserError {
            return .failure(error)
        } catch {
            return .failure(.invalidField(field: "表达式", value: trimmed, reason: error.localizedDescription))
        }
    }

    private var parsedExpression: CronExpression? {
        if case .success(let value)? = parseResult { return value }
        return nil
    }

    private var errorMessage: String? {
        if case .failure(let error)? = parseResult {
            return error.errorDescription ?? "Cron 解析失败"
        }
        return nil
    }

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        return cal
    }

    // MARK: - 输出区

    @ViewBuilder
    private func parsedSection(_ expression: CronExpression) -> some View {
        ToolSectionTitle("Parsed Fields")
        if expression.raw.hasPrefix("@") {
            Text("宏展开：\(expression.expanded)")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
            fieldRow("Minute", expression.minute.sorted().map(String.init).joined(separator: ", "))
            fieldRow("Hour", expression.hour.sorted().map(String.init).joined(separator: ", "))
            fieldRow("Day of Month", expression.dayOfMonth.sorted().map(String.init).joined(separator: ", "))
            fieldRow(
                "Month",
                expression.month.sorted().map { CronParserLogic.monthName(for: $0) }.joined(separator: ", ")
            )
            fieldRow(
                "Day of Week",
                expression.dayOfWeek.sorted().map { CronParserLogic.weekdayName(for: $0) }.joined(separator: ", ")
            )
            fieldRow(
                "Day Rule",
                expression.usesDayOrSemantics
                    ? "OR（日与周同时受限，命中任一即可）"
                    : "AND（日与周同时满足）"
            )
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func occurrencesSection(_ expression: CronExpression) -> some View {
        let dates = expression.nextOccurrences(from: Date(), count: count, calendar: calendar)
        ToolSectionTitle("Next Occurrences")
        if dates.isEmpty {
            Text("未来 60 年内没有匹配的时间点")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(Array(dates.enumerated()), id: \.offset) { item in
                    GridRow(alignment: .firstTextBaseline) {
                        Text("#\(item.offset + 1)")
                            .foregroundStyle(.secondary)
                        Text(formatDate(item.element))
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func fieldRow(_ label: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .font(.system(.body, design: .monospaced))
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm EEE"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        return formatter.string(from: date)
    }
}
