import SwiftUI

enum Hex2ASCIITool {
    static let tool = Tool(
        id: "hex2ascii",
        name: "Hex 转 ASCII",
        subtitle: "将十六进制字符串转换为 ASCII 文本",
        icon: "arrow.right.circle",
        category: .converter,
        keywords: ["Hex", "ASCII", "转换"]
    ) {
        Hex2ASCIIView()
    }
}

struct Hex2ASCIIView: View {
    @State private var input: String = ""

    private var evaluation: (text: String, error: String?) {
        do {
            return (try Hex2ASCIILogic.decode(input), nil)
        } catch {
            return ("", error.localizedDescription)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ToolSectionTitle("Hex Input")
                Spacer()
                PasteButton(text: $input)
                Button("Clear") { input = "" }
            }
            MonospaceTextEditor(
                placeholder: "例如：48 65 6C 6C 6F 或 0x48,0x65,0x6C,0x6C,0x6F",
                text: $input,
                minHeight: 140
            )
            Text("支持空格、逗号、换行分隔与 0x 前缀；十六进制数字总数必须为偶数。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let error = evaluation.error {
                ErrorBanner(message: error)
            }

            HStack {
                ToolSectionTitle("ASCII Output")
                Spacer()
                CopyButton(text: evaluation.text)
            }
            OutputBox(text: evaluation.text, minHeight: 140, placeholder: "结果")
        }
    }
}
