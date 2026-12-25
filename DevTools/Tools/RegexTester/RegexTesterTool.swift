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
                text: RegexTesterLogic.report(for: result.matches),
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
}
