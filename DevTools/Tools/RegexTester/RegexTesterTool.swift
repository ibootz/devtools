import SwiftUI

enum RegexTesterTool {
    static let tool = Tool(
        id: "regextester",
        name: "正则表达式测试",
        subtitle: "测试正则表达式，查看匹配项与捕获组",
        icon: "text.magnifyingglass",
        category: .inspector,
        keywords: ["RegExp", "Regex", "正则"]
    ) {
        RegexTesterView()
    }
}

struct RegexTesterView: View {
    private struct Request: Equatable {
        var pattern = ""
        var text = ""
        var template = "$0"
        var options = RegexTesterOptions()
    }

    private struct Outcome: Sendable {
        var result: RegexTestResult?
        var report = ""
        var error: String?
    }

    private enum Output { case matches, replaced }

    /// 高亮太多会拖慢编辑，超出部分只列在匹配详情里。
    private static let highlightLimit = 1_000

    @State private var request = Request()
    @State private var output = Output.matches
    /// 正则可能很慢（回溯），一律放后台，界面不会被卡住。
    @State private var outcome = BackgroundValue(Outcome(), syncLimit: 0, debounce: .milliseconds(80))

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            LineInput("正则", text: $request.pattern, placeholder: #"(\w+)@(\w+\.\w+)"#, isPrimary: false)
            OptionBar {
                Toggle("忽略大小写", isOn: $request.options.ignoreCase)
                Toggle("多行模式（^ $ 匹配每行）", isOn: $request.options.multiline)
                Toggle("点号匹配换行", isOn: $request.options.dotMatchesLineSeparators)
                Toggle("忽略空白与注释", isOn: $request.options.allowCommentsAndWhitespace)
            }
            if let error = outcome.value.error { ErrorBanner(message: error) }
            ToolSplit {
                CodeInput("测试文本", text: $request.text, placeholder: "输入要匹配的文本", highlights: highlights)
                VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
                    HStack(spacing: Theme.Spacing.regular) {
                        ModePicker("输出", selection: $output, options: [(.matches, "匹配详情"), (.replaced, "替换结果")])
                        if let result = outcome.value.result {
                            StatusBadge(
                                text: result.isMatch ? "\(result.matchCount) 个匹配" : "没有匹配",
                                color: result.isMatch ? .green : .gray
                            )
                        }
                    }
                    if output == .replaced {
                        LineInput("替换为", text: $request.template, placeholder: "$1-$2（$0 为整段匹配）", isPrimary: false)
                    }
                    CodeOutput(
                        output == .matches ? "匹配详情" : "替换结果",
                        text: output == .matches ? outcome.value.report : outcome.value.result?.replaced ?? "",
                        placeholder: output == .matches ? "匹配到的内容与捕获组" : "替换后的文本",
                        isUpdating: outcome.isUpdating
                    )
                }
            }
        }
        .onChange(of: request) { recompute() }
    }

    private var highlights: [TextHighlight] {
        (outcome.value.result?.matches.prefix(Self.highlightLimit) ?? []).map { match in
            // 相邻匹配用两种底色区分。
            let color: NSColor = match.index.isMultiple(of: 2) ? .systemYellow : .systemOrange
            return TextHighlight(range: match.range, background: color.withAlphaComponent(0.35))
        }
    }

    private func recompute() {
        outcome.update(size: request.pattern.utf8.count) { [request] in
            guard !request.pattern.isEmpty else { return Outcome() }
            do {
                let result = try RegexTesterLogic.test(
                    pattern: request.pattern,
                    text: request.text,
                    options: request.options,
                    replacementTemplate: request.template
                )
                return Outcome(result: result, report: RegexTesterLogic.report(for: result.matches))
            } catch {
                return Outcome(error: error.localizedDescription)
            }
        }
    }
}
