import SwiftUI

enum HashingTool {
    static let tool = Tool(
        id: "hashing",
        name: "哈希生成器",
        subtitle: "计算字符串的 MD5、SHA1、SHA2 系列哈希",
        icon: "number.square",
        category: .generator,
        keywords: ["Hash", "MD5", "SHA", "哈希"]
    ) {
        HashingView()
    }
}

struct HashingView: View {
    @State private var input = ""
    @State private var uppercase = false

    private var results: [HashResult] {
        HashingLogic.allHashes(of: input, uppercase: uppercase)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ToolSectionTitle("Input")
            MonospaceTextEditor(placeholder: "Enter text to hash...", text: $input, minHeight: 140)

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                Toggle("Uppercase", isOn: $uppercase)
                    .toggleStyle(.checkbox)
            }

            if input.isEmpty {
                Text("输入文本后将实时显示 MD5、SHA-1、SHA-256、SHA-384、SHA-512 结果。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ToolSectionTitle("Hashes")
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(results) { result in
                        GridRow(alignment: .firstTextBaseline) {
                            Text(result.algorithm.title)
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                            Text(result.value)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                            CopyButton(text: result.value)
                        }
                    }
                }
            }
        }
    }
}
