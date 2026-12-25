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
    private struct Request: Equatable {
        var input = ""
        var options = LineSortOptions()
    }

    @State private var request = Request()
    @State private var result = BackgroundValue<LineSortResult?>(nil)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            OptionBar {
                ModePicker("顺序", selection: $request.options.ascending, options: [(true, "升序"), (false, "降序")])
                Toggle("大小写敏感", isOn: $request.options.caseSensitive)
                Toggle("去重", isOn: $request.options.dedupe)
                Toggle("去除首尾空白", isOn: $request.options.trimWhitespace)
                Toggle("去除空行", isOn: $request.options.removeEmptyLines)
                Toggle("反序", isOn: $request.options.reverse)
            }
            ToolSplit {
                CodeInput("文本", text: $request.input, placeholder: "banana\napple\ncherry\napple")
                CodeOutput(
                    "排序结果",
                    text: result.value?.text ?? "",
                    placeholder: "结果会实时显示在这里",
                    isUpdating: result.isUpdating
                )
            }
            if let stats = result.value?.stats {
                HintText("输入 \(stats.inputLines) 行 → 输出 \(stats.outputLines) 行；去重 \(stats.duplicatesRemoved) 行，去空行 \(stats.emptyLinesRemoved) 行，去首尾空白 \(stats.trimmedLines) 行")
            }
        }
        .onChange(of: request) {
            result.update(size: request.input.utf8.count) { [request] in
                request.input.isEmpty ? nil : LineSortDedupeLogic.process(request.input, options: request.options)
            }
        }
    }
}
