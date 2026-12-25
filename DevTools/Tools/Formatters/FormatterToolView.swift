import SwiftUI

/// 格式化工具的共享视图：输入 → Beautify / Minify → 输出。
/// 各工具通过传入自己的纯逻辑函数复用本视图。
struct FormatterToolView: View {
    enum Action {
        case beautify
        case minify
    }

    let inputPlaceholder: String
    let outputPlaceholder: String
    let beautify: (String, FormatterOptions) throws -> String
    let minify: (String) throws -> String

    @State private var input = ""
    @State private var output = ""
    @State private var errorMessage: String?
    @State private var indent: FormatterIndent = .twoSpaces
    @State private var lastAction: Action = .beautify

    init(
        inputPlaceholder: String,
        outputPlaceholder: String = "Output",
        beautify: @escaping (String, FormatterOptions) throws -> String,
        minify: @escaping (String) throws -> String
    ) {
        self.inputPlaceholder = inputPlaceholder
        self.outputPlaceholder = outputPlaceholder
        self.beautify = beautify
        self.minify = minify
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle("Input")
            MonospaceTextEditor(placeholder: inputPlaceholder, text: $input, minHeight: 200)

            HStack(spacing: 8) {
                PasteButton(text: $input, title: "Clipboard")
                Button("Clear") {
                    input = ""
                    output = ""
                    errorMessage = nil
                }
                Spacer()
                Text("Indent:")
                    .foregroundStyle(.secondary)
                Picker("Indent", selection: $indent) {
                    ForEach(FormatterIndent.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .labelsHidden()
                .frame(width: 110)
            }

            HStack(spacing: 8) {
                Button("Beautify") { run(.beautify) }
                    .buttonStyle(.borderedProminent)
                Button("Minify") { run(.minify) }
                Spacer()
            }

            if let message = errorMessage {
                ErrorBanner(message: message)
            }

            ToolSectionTitle("Output")
            OutputBox(text: output, minHeight: 200, placeholder: outputPlaceholder)

            HStack {
                Spacer()
                CopyButton(text: output, title: "Copy")
            }
        }
        .onChange(of: indent) { _, _ in
            if !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                run(lastAction)
            }
        }
    }

    private func run(_ action: Action) {
        lastAction = action
        errorMessage = nil
        do {
            switch action {
            case .beautify:
                output = try beautify(input, FormatterOptions(indent: indent))
            case .minify:
                output = try minify(input)
            }
        } catch {
            output = ""
            errorMessage = error.localizedDescription
        }
    }
}
