import SwiftUI

enum Base64EncodeTool {
    static let tool = Tool(
        id: "base64encode",
        name: "Base64 字符串编解码",
        subtitle: "对字符串进行 Base64 编码或解码",
        icon: "textformat.abc",
        category: .encoder,
        keywords: ["Base64", "Encode", "Decode", "编码"]
    ) {
        Base64EncodeView()
    }
}

struct Base64EncodeView: View {
    private enum Direction: String, CaseIterable, Identifiable {
        case encode
        case decode

        var id: String { rawValue }
        var title: String { self == .encode ? "Encode" : "Decode" }
    }

    @State private var direction: Direction = .encode
    @State private var input: String = ""
    @State private var variant: Base64EncodeVariant = .standard
    @State private var includePadding: Bool = true
    @State private var wrapAt76: Bool = false

    private var evaluation: (text: String, error: String?) {
        switch direction {
        case .encode:
            let options = Base64EncodeOptions(
                variant: variant,
                includePadding: includePadding,
                wrapAt76: wrapAt76
            )
            return (Base64EncodeLogic.encode(input, options: options), nil)
        case .decode:
            do {
                return (try Base64EncodeLogic.decode(input), nil)
            } catch {
                return ("", error.localizedDescription)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("方向", selection: $direction) {
                ForEach(Direction.allCases) { direction in
                    Text(direction.title).tag(direction)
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
            MonospaceTextEditor(placeholder: "输入要编码或解码的文本", text: $input, minHeight: 150)

            if direction == .encode {
                ToolSectionTitle("Options")
                HStack(spacing: 16) {
                    Picker("字母表", selection: $variant) {
                        ForEach(Base64EncodeVariant.allCases) { variant in
                            Text(variant.title).tag(variant)
                        }
                    }
                    .frame(maxWidth: 240)

                    Toggle("包含填充 (=)", isOn: $includePadding)
                    Toggle("每 76 字符换行", isOn: $wrapAt76)
                    Spacer()
                }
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
