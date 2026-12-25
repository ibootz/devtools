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
    @State private var oldText = ""
    @State private var newText = ""
    @State private var granularity: TextDiffGranularity = .line
    @State private var result = TextDiffLogic.diff(old: "", new: "", granularity: .line)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            inputSection
            controlSection
            diffSection
            unifiedSection
        }
        .onAppear { recompute() }
        .onChange(of: oldText) { _, _ in recompute() }
        .onChange(of: newText) { _, _ in recompute() }
        .onChange(of: granularity) { _, _ in recompute() }
    }

    // MARK: - 输入区

    private var inputSection: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    ToolSectionTitle("原始文本")
                    Spacer()
                    PasteButton(text: $oldText, title: "粘贴")
                    Button("清空") { oldText = "" }
                }
                MonospaceTextEditor(placeholder: "输入原始文本", text: $oldText, minHeight: 180)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    ToolSectionTitle("新文本")
                    Spacer()
                    PasteButton(text: $newText, title: "粘贴")
                    Button("清空") { newText = "" }
                }
                MonospaceTextEditor(placeholder: "输入新文本", text: $newText, minHeight: 180)
            }
        }
    }

    private var controlSection: some View {
        HStack(spacing: 12) {
            Picker("粒度", selection: $granularity) {
                ForEach(TextDiffGranularity.allCases) { granularity in
                    Text(granularity.title).tag(granularity)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 240)

            if result.isIdentical {
                Text("两段文本完全一致")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text("删除 \(result.removedCount) · 新增 \(result.addedCount)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    // MARK: - 差异视图

    private var diffSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ToolSectionTitle("差异视图")
            ScrollView {
                if result.segments.isEmpty {
                    Text(oldText.isEmpty && newText.isEmpty ? "输入两段文本以查看差异" : "没有差异")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                } else {
                    Text(attributedDiff)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
            }
            .frame(minHeight: 150, maxHeight: 280)
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
        }
    }

    private var attributedDiff: AttributedString {
        var output = AttributedString()
        for segment in result.segments {
            var piece = AttributedString(segment.text)
            switch segment.operation {
            case .equal:
                break
            case .delete:
                piece.foregroundColor = .red
                piece.backgroundColor = Color.red.opacity(0.14)
            case .insert:
                piece.foregroundColor = .green
                piece.backgroundColor = Color.green.opacity(0.14)
            }
            output.append(piece)
        }
        return output
    }

    // MARK: - Unified Diff

    private var unifiedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                ToolSectionTitle("Unified Diff")
                Spacer()
                CopyButton(text: result.unifiedDiff)
            }
            OutputBox(
                text: result.unifiedDiff,
                minHeight: 140,
                placeholder: "两段文本完全一致，没有差异"
            )
        }
    }

    // MARK: - 计算

    private func recompute() {
        result = TextDiffLogic.diff(old: oldText, new: newText, granularity: granularity)
    }
}
