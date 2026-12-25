import SwiftUI

enum JSONFormatterTool {
    static let tool = Tool(
        id: "jsonformatter",
        name: "JSON 格式化/校验",
        subtitle: "美化、压缩、排序并校验 JSON",
        icon: "curlybraces",
        category: .formatter,
        keywords: ["JSON", "Format", "Validate", "Beautify", "Minify"]
    ) {
        JSONFormatterView()
    }
}

struct JSONFormatterView: View {
    @State private var input = ""
    @State private var output = ""
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var indentStyle: JSONFormatterLogic.IndentStyle = .twoSpaces
    @State private var sortKeys = false
    @State private var escapeNonASCII = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            inputSection
            optionsSection
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            if let statusMessage {
                Label(statusMessage, systemImage: "checkmark.circle")
                    .font(.callout)
                    .foregroundStyle(.green)
                    .textSelection(.enabled)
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
                Button("Format") { runFormat() }
                Button("Minify") { runMinify() }
                Button("Validate") { runValidate() }
                Button("Clear") { clear() }
                Spacer()
            }
        }
    }

    // MARK: - 选项区

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolSectionTitle("Options")
            HStack(spacing: 16) {
                Picker("Indentation", selection: $indentStyle) {
                    ForEach(JSONFormatterLogic.IndentStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .frame(maxWidth: 240)

                Toggle("Sort keys", isOn: $sortKeys)
                    .toggleStyle(.checkbox)

                Toggle("Escape non-ASCII", isOn: $escapeNonASCII)
                    .toggleStyle(.checkbox)

                Spacer()
            }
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
                placeholder: "格式化后的 JSON 会显示在这里"
            )
        }
    }

    // MARK: - 操作

    private var options: JSONFormatterLogic.Options {
        JSONFormatterLogic.Options(
            indentStyle: indentStyle,
            sortKeys: sortKeys,
            escapeNonASCII: escapeNonASCII
        )
    }

    private func runFormat() {
        perform {
            try JSONFormatterLogic.format(input, options: options)
        }
    }

    private func runMinify() {
        perform {
            try JSONFormatterLogic.minify(input, options: options)
        }
    }

    private func runValidate() {
        do {
            let info = try JSONFormatterLogic.validate(input)
            output = ""
            errorMessage = nil
            statusMessage = info.summary
        } catch {
            output = ""
            statusMessage = nil
            errorMessage = describe(error)
        }
    }

    private func perform(_ action: () throws -> String) {
        do {
            output = try action()
            errorMessage = nil
            statusMessage = nil
        } catch {
            output = ""
            statusMessage = nil
            errorMessage = describe(error)
        }
    }

    private func clear() {
        input = ""
        output = ""
        errorMessage = nil
        statusMessage = nil
    }

    private func describe(_ error: Error) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
