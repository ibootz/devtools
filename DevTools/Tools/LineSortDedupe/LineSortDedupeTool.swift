import SwiftUI

enum LineSortDedupeTool {
    static let tool = Tool(
        id: "linesortdedupe",
        name: "行排序/去重",
        subtitle: "对多行文本排序并去重",
        icon: "list.number",
        category: .converter,
        keywords: ["Line", "Sort", "Dedupe", "排序", "去重"]
    ) {
        LineSortDedupeView()
    }
}

struct LineSortDedupeView: View {
    @State private var input = ""
    @State private var options = LineSortOptions()

    private var result: LineSortResult? {
        guard !input.isEmpty else { return nil }
        return LineSortDedupeLogic.process(input, options: options)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle("Input")
            MonospaceTextEditor(
                placeholder: "banana\napple\ncherry\napple",
                text: $input,
                minHeight: 180
            )

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                Picker("顺序", selection: $options.ascending) {
                    Text("升序").tag(true)
                    Text("降序").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 180)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("大小写敏感", isOn: $options.caseSensitive)
                Toggle("去重", isOn: $options.dedupe)
                Toggle("去除首尾空白", isOn: $options.trimWhitespace)
                Toggle("去除空行", isOn: $options.removeEmptyLines)
                Toggle("反序", isOn: $options.reverse)
            }
            .toggleStyle(.checkbox)
            .font(.callout)

            if let result {
                Text("输入 \(result.stats.inputLines) 行 → 输出 \(result.stats.outputLines) 行（去重 \(result.stats.duplicatesRemoved)，去空行 \(result.stats.emptyLinesRemoved)，trim \(result.stats.trimmedLines)）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                ToolSectionTitle("Output")
                Spacer()
                CopyButton(text: result?.text ?? "")
            }
            OutputBox(text: result?.text ?? "", minHeight: 200, placeholder: "排序结果")
        }
    }
}
