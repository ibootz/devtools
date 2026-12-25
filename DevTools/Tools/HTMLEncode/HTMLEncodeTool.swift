import SwiftUI

enum HTMLEncodeTool {
    static let tool = Tool(
        id: "htmlencode",
        name: "HTML 实体编解码",
        subtitle: "对字符串中的 HTML 实体进行编码或解码",
        icon: "chevron.left.forwardslash.chevron.right",
        category: .encoder,
        keywords: ["HTML", "Entity", "Escape", "实体"]
    ) {
        HTMLEncodeView()
    }
}

struct HTMLEncodeView: View {
    private enum Direction: String, CaseIterable, Identifiable {
        case encode
        case decode

        var id: String { rawValue }
        var title: String { self == .encode ? "Encode" : "Decode" }
    }

    @State private var direction: Direction = .encode
    @State private var input: String = ""
    @State private var encodeNonASCII: Bool = false
    @State private var useNamedReferences: Bool = true
    @State private var useDecimalFormat: Bool = false

    private var outputText: String {
        switch direction {
        case .encode:
            return HTMLEncodeLogic.encode(
                input,
                options: HTMLEncodeOptions(
                    encodeNonASCII: encodeNonASCII,
                    useNamedReferences: useNamedReferences,
                    useDecimalFormat: useDecimalFormat
                )
            )
        case .decode:
            return HTMLEncodeLogic.decode(input)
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
                placeholder: direction == .encode ? "输入包含 < > & \" ' 的文本" : "输入包含 &amp; &#x4E2D; 等实体的文本",
                text: $input,
                minHeight: 150
            )

            if direction == .encode {
                ToolSectionTitle("Options")
                HStack(spacing: 20) {
                    Toggle("编码非 ASCII 字符", isOn: $encodeNonASCII)
                    Toggle("使用命名实体（&copy;）", isOn: $useNamedReferences)
                    Toggle("十进制数字实体（&#20013;）", isOn: $useDecimalFormat)
                    Spacer()
                }
                .toggleStyle(.checkbox)
                .font(.callout)
            }

            HStack {
                ToolSectionTitle("Output")
                Spacer()
                CopyButton(text: outputText)
            }
            OutputBox(text: outputText, minHeight: 150, placeholder: "结果")
        }
    }
}
