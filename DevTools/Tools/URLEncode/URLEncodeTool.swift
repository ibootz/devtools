import SwiftUI

enum URLEncodeTool {
    static let tool = Tool(
        id: "urlencode",
        name: "URL 编解码",
        subtitle: "对 URL 进行编码和解码",
        icon: "link",
        category: .encoder,
        keywords: ["URL", "Encode", "Decode", "RFC3986"]
    ) {
        URLEncodeView()
    }
}

struct URLEncodeView: View {
    private enum Direction: String, CaseIterable, Identifiable {
        case encode
        case decode

        var id: String { rawValue }
        var title: String { self == .encode ? "Encode" : "Decode" }
    }

    @State private var direction: Direction = .encode
    @State private var mode: URLEncodeMode = .rfc3986
    @State private var input: String = ""

    private var evaluation: (text: String, error: String?) {
        switch direction {
        case .encode:
            return (URLEncodeLogic.encode(input, mode: mode), nil)
        case .decode:
            do {
                return (try URLEncodeLogic.decode(input, mode: mode), nil)
            } catch {
                return ("", error.localizedDescription)
            }
        }
    }

    private var hintText: String {
        switch (direction, mode) {
        case (.encode, .rfc3986):
            return "只保留未保留字符 A-Z a-z 0-9 - . _ ~，其余按 UTF-8 字节编码为 %XX"
        case (.encode, .form):
            return "空格编码为 +，保留 A-Z a-z 0-9 * - . _，其余按 UTF-8 字节编码为 %XX"
        case (.decode, .rfc3986):
            return "解析 %XX 为字节；+ 按字面保留"
        case (.decode, .form):
            return "解析 %XX 为字节；+ 还原为空格"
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

            ToolSectionTitle("Options")
            HStack(spacing: 12) {
                Picker("模式", selection: $mode) {
                    ForEach(URLEncodeMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .frame(maxWidth: 280)

                Text(hintText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            HStack {
                ToolSectionTitle("Input")
                Spacer()
                PasteButton(text: $input)
                Button("Clear") { input = "" }
            }
            MonospaceTextEditor(
                placeholder: direction == .encode ? "输入要编码的文本，例如 https://example.com/a b?x=1&y=中" : "输入要解码的文本，例如 %E4%B8%AD%E6%96%87",
                text: $input,
                minHeight: 150
            )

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
