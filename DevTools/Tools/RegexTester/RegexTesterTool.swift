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
    @State private var pattern = ""
    @State private var testText = ""
    @State private var replacementTemplate = "$0"
    @State private var options = RegexTesterOptions()

    @State private var result: RegexTestResult?
    @State private var errorMessage: String?

    private let maxDisplayedMatches = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            patternSection
            optionsSection
            testTextSection

            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }

            if let result {
                resultSection(result)
            }

            replacementSection
        }
        .onAppear { recompute() }
        .onChange(of: pattern) { _, _ in recompute() }
        .onChange(of: testText) { _, _ in recompute() }
        .onChange(of: replacementTemplate) { _, _ in recompute() }
        .onChange(of: options) { _, _ in recompute() }
    }

    // MARK: - 输入区

    private var patternSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ToolSectionTitle("正则表达式")
            TextField("例如 (\\w+)@(\\w+\\.\\w+)", text: $pattern)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            HStack(spacing: 8) {
                PasteButton(text: $pattern, title: "粘贴")
                Button("清空") { pattern = "" }
            }
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ToolSectionTitle("选项")
            HStack(spacing: 16) {
                Toggle("忽略大小写", isOn: $options.ignoreCase)
                Toggle("多行模式 (^ $ 匹配每行)", isOn: $options.multiline)
            }
            .toggleStyle(.checkbox)
            HStack(spacing: 16) {
                Toggle("点号匹配换行", isOn: $options.dotMatchesLineSeparators)
                Toggle("忽略空白与注释", isOn: $options.allowCommentsAndWhitespace)
            }
            .toggleStyle(.checkbox)
        }
    }

    private var testTextSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ToolSectionTitle("测试文本")
            MonospaceTextEditor(placeholder: "输入要匹配的文本", text: $testText, minHeight: 120)
            HStack(spacing: 8) {
                PasteButton(text: $testText, title: "粘贴")
                Button("清空") { testText = "" }
            }
        }
    }

    // MARK: - 输出区

    private func resultSection(_ result: RegexTestResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ToolSectionTitle("匹配结果")
            Text(result.matches.isEmpty ? "没有匹配" : "共 \(result.matchCount) 个匹配")
                .font(.callout)
                .foregroundStyle(result.matches.isEmpty ? Color.secondary : Color.primary)
            OutputBox(
                text: formattedMatches(result),
                minHeight: 120,
                placeholder: "没有匹配项"
            )
        }
    }

    private var replacementSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ToolSectionTitle("替换结果")
            TextField("替换模板，例如 $1-$2（$0 为整段匹配）", text: $replacementTemplate)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            HStack {
                Spacer()
                CopyButton(text: result?.replaced ?? "")
            }
            OutputBox(text: result?.replaced ?? "", minHeight: 90, placeholder: "替换结果")
        }
    }

    // MARK: - 计算

    private func recompute() {
        guard !pattern.isEmpty else {
            result = nil
            errorMessage = nil
            return
        }
        do {
            result = try RegexTesterLogic.test(
                pattern: pattern,
                text: testText,
                options: options,
                replacementTemplate: replacementTemplate
            )
            errorMessage = nil
        } catch {
            result = nil
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func formattedMatches(_ result: RegexTestResult) -> String {
        guard !result.matches.isEmpty else { return "" }
        var lines: [String] = []
        let shown = result.matches.prefix(maxDisplayedMatches)
        for match in shown {
            lines.append("#\(match.index + 1)  位置 \(match.range.location) 长度 \(match.range.length)  \"\(escape(match.text))\"")
            for group in match.groups {
                if let text = group.text, let range = group.range {
                    lines.append("    捕获组 \(group.index): \"\(escape(text))\"  位置 \(range.location) 长度 \(range.length)")
                } else {
                    lines.append("    捕获组 \(group.index): 未匹配")
                }
            }
        }
        if result.matches.count > shown.count {
            lines.append("…… 共 \(result.matches.count) 个匹配，仅显示前 \(maxDisplayedMatches) 个")
        }
        return lines.joined(separator: "\n")
    }

    private func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }
}
