import SwiftUI

enum YAMLToJSONTool {
    static let tool = Tool(
        id: "yaml2json",
        name: "YAML 转 JSON",
        subtitle: "将 YAML 字符串转换为 JSON",
        icon: "arrow.triangle.2.circlepath",
        category: .converter,
        keywords: ["YAML", "JSON", "转换"]
    ) {
        YAMLToJSONView()
    }
}

struct YAMLToJSONView: View {
    @State private var input = ""
    @State private var output = ""
    @State private var errorMessage: String?
    @State private var indentation: JSONFormatterLogic.IndentStyle = .twoSpaces

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            inputSection
            optionsSection
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            outputSection
        }
    }

    // MARK: - 输入区

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolSectionTitle("Input")
            MonospaceTextEditor(
                placeholder: "输入 YAML，例如 name: DevTools\nversion: 1",
                text: $input,
                minHeight: 180
            )
            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Convert") { runConvert() }
                Button("Clear") { clear() }
                Spacer()
            }
            Text("支持映射、序列、嵌套、行内 {} []、单双引号字符串、注释与 | > 块标量")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 选项区

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolSectionTitle("Options")
            Picker("Indentation", selection: $indentation) {
                ForEach(JSONFormatterLogic.IndentStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .frame(maxWidth: 240)
        }
    }

    // MARK: - 输出区

    private var outputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ToolSectionTitle("Output")
                Spacer()
                CopyButton(text: output)
            }
            OutputBox(
                text: output,
                minHeight: 220,
                placeholder: "转换后的 JSON 会显示在这里"
            )
        }
    }

    // MARK: - 操作

    private func runConvert() {
        do {
            output = try YAMLToJSONLogic.convert(input, indentation: indentation)
            errorMessage = nil
        } catch {
            output = ""
            errorMessage = describe(error)
        }
    }

    private func clear() {
        input = ""
        output = ""
        errorMessage = nil
    }

    private func describe(_ error: Error) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
