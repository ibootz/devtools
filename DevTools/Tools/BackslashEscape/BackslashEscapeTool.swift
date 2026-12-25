import SwiftUI

enum BackslashEscapeTool {
    static let tool = Tool(
        id: "backslash",
        name: "反斜杠转义/反转义",
        subtitle: "对字符串进行反斜杠转义或反转义",
        icon: "escape",
        category: .encoder,
        keywords: ["Backslash", "Escape", "Unescape", "转义"]
    ) {
        BackslashEscapeView()
    }
}

struct BackslashEscapeView: View {
    private enum Direction: String, CaseIterable, Identifiable {
        case escape
        case unescape

        var id: String { rawValue }
        var title: String { self == .escape ? "Escape" : "Unescape" }
    }

    @State private var direction: Direction = .escape
    @State private var input: String = ""
    @State private var escapeSlash: Bool = false
    @State private var escapeUnicodeNonASCII: Bool = false

    private var evaluation: (text: String, error: String?) {
        switch direction {
        case .escape:
            let options = BackslashEscapeOptions(
                escapeSlash: escapeSlash,
                escapeUnicodeNonASCII: escapeUnicodeNonASCII
            )
            return (BackslashEscapeLogic.escape(input, options: options), nil)
        case .unescape:
            do {
                return (try BackslashEscapeLogic.unescape(input), nil)
            } catch {
                return ("", error.localizedDescription)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("方向", selection: $direction) {
                ForEach(Direction.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 280)

            HStack {
                ToolSectionTitle("Input")
                Spacer()
                PasteButton(text: $input)
                Button("Clear") { input = "" }
            }
            MonospaceTextEditor(
                placeholder: direction == .escape ? "输入包含换行、制表符、引号的文本" : "输入包含 \\n \\t \\\" \\u4E2D 等转义序列的文本",
                text: $input,
                minHeight: 150
            )

            if direction == .escape {
                ToolSectionTitle("Options")
                HStack(spacing: 20) {
                    Toggle("转义斜杠（\\/）", isOn: $escapeSlash)
                    Toggle("非 ASCII 字符转义为 \\uXXXX", isOn: $escapeUnicodeNonASCII)
                    Spacer()
                }
                .toggleStyle(.checkbox)
                .font(.callout)
            }

            if let error = evaluation.error {
                ErrorBanner(message: error)
            }

            HStack {
                ToolSectionTitle("Output")
                Spacer()
                CopyButton(text: evaluation.text)
            }
            OutputBox(text: evaluation.text, minHeight: 150, placeholder: "结果")
        }
    }
}
