import SwiftUI

enum ASCII2HexTool {
    static let tool = Tool(
        id: "ascii2hex",
        name: "ASCII 转 Hex",
        subtitle: "将 ASCII 文本转换为十六进制字符串",
        icon: "arrow.left.circle",
        category: .converter,
        keywords: ["ASCII", "Hex", "转换"]
    ) {
        ASCII2HexView()
    }
}

struct ASCII2HexView: View {
    @State private var input: String = ""
    @State private var separator: ASCII2HexSeparator = .space
    @State private var letterCase: ASCII2HexCase = .uppercase

    private var outputText: String {
        ASCII2HexLogic.encode(
            input,
            options: ASCII2HexOptions(separator: separator, letterCase: letterCase)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ToolSectionTitle("Text Input")
                Spacer()
                PasteButton(text: $input)
                Button("Clear") { input = "" }
            }
            MonospaceTextEditor(
                placeholder: "输入文本（按 UTF-8 字节转换为十六进制）",
                text: $input,
                minHeight: 140
            )

            ToolSectionTitle("Options")
            HStack(spacing: 16) {
                Picker("分隔符", selection: $separator) {
                    ForEach(ASCII2HexSeparator.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .frame(maxWidth: 220)

                Picker("大小写", selection: $letterCase) {
                    ForEach(ASCII2HexCase.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .frame(maxWidth: 200)

                Spacer()
            }

            HStack {
                ToolSectionTitle("Hex Output")
                Spacer()
                CopyButton(text: outputText)
            }
            OutputBox(text: outputText, minHeight: 140, placeholder: "结果")
        }
    }
}
