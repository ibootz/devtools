import SwiftUI

enum JSONToYAMLTool {
    static let tool = Tool(
        id: "json2yaml",
        name: "JSON 转 YAML",
        subtitle: "将 JSON 字符串转换为 YAML",
        icon: "arrow.triangle.2.circlepath",
        category: .converter,
        keywords: ["JSON", "YAML", "转换"]
    ) {
        JSONToYAMLView()
    }
}

struct JSONToYAMLView: View {
    @State private var input = ""
    @State private var output = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            inputSection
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
                placeholder: "输入 JSON，例如 {\"name\": \"DevTools\", \"version\": 1}",
                text: $input,
                minHeight: 180
            )
            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Convert") { runConvert() }
                Button("Clear") { clear() }
                Spacer()
            }
            Text("输出为块风格 YAML（2 空格缩进），含特殊字符的字符串会自动加双引号")
                .font(.caption)
                .foregroundStyle(.secondary)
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
                placeholder: "转换后的 YAML 会显示在这里"
            )
        }
    }

    // MARK: - 操作

    private func runConvert() {
        do {
            output = try JSONToYAMLLogic.convert(input)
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
