import SwiftUI

enum TextDiffTool {
    static let tool = Tool(
        id: "textdiff",
        name: "文本差异对比",
        subtitle: "按字符、单词或行比较两段文本",
        icon: "arrow.left.arrow.right",
        category: .inspector,
        keywords: ["Diff", "Text", "对比", "差异"]
    ) {
        TextDiffView()
    }
}

struct TextDiffView: View {
    private struct Request: Equatable {
        var old = ""
        var new = ""
        var granularity = TextDiffGranularity.line
    }

    /// 行内高亮用的整段文本与着色范围，随比较结果一起在后台算好。
    private struct Outcome: Sendable {
        var result: TextDiffResult?
        var text = ""
        var highlights: [TextHighlight] = []
    }

    private enum Output { case inline, unified }

    @State private var request = Request()
    @State private var output = Output.inline
    @State private var outcome = BackgroundValue(Outcome(), syncLimit: 4_096)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            ToolSplit {
                CodeInput("原始文本", text: $request.old, placeholder: "输入原始文本", minHeight: 160)
                CodeInput("新文本", text: $request.new, placeholder: "输入新文本", minHeight: 160, isPrimary: false)
            }
            OptionBar {
                ModePicker("粒度", selection: $request.granularity, options: TextDiffGranularity.allCases.map { ($0, $0.title) })
                ModePicker("显示", selection: $output, options: [(.inline, "行内高亮"), (.unified, "Unified Diff")])
                if let result = outcome.value.result {
                    if result.isIdentical {
                        StatusBadge(text: "完全一致", systemImage: "equal", color: .green)
                    } else {
                        StatusBadge(text: "删除 \(result.removedCount)", systemImage: "minus", color: .red)
                        StatusBadge(text: "新增 \(result.addedCount)", systemImage: "plus", color: .green)
                    }
                }
            }
            CodeOutput(
                "差异",
                text: output == .inline ? outcome.value.text : outcome.value.result?.unifiedDiff ?? "",
                placeholder: outcome.value.result == nil ? "输入两段文本后显示差异" : "两段文本完全一致",
                isUpdating: outcome.isUpdating,
                highlights: output == .inline ? outcome.value.highlights : []
            )
        }
        .onChange(of: request) { recompute() }
    }

    private func recompute() {
        outcome.update(size: request.old.utf8.count + request.new.utf8.count) { [request] in
            guard !(request.old.isEmpty && request.new.isEmpty) else { return Outcome() }
            let result = TextDiffLogic.diff(old: request.old, new: request.new, granularity: request.granularity)
            var outcome = Outcome(result: result)
            var location = 0
            for segment in result.segments {
                let range = NSRange(location: location, length: segment.text.utf16.count)
                location += range.length
                outcome.text += segment.text
                switch segment.operation {
                case .equal: break
                case .delete: outcome.highlights.append(Self.highlight(range, .systemRed))
                case .insert: outcome.highlights.append(Self.highlight(range, .systemGreen))
                }
            }
            return outcome
        }
    }

    nonisolated private static func highlight(_ range: NSRange, _ color: NSColor) -> TextHighlight {
        TextHighlight(range: range, background: color.withAlphaComponent(0.18), foreground: color)
    }
}
