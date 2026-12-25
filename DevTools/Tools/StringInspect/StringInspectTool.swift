import SwiftUI
import AppKit

enum StringInspectTool {
    static let tool = Tool(
        id: "stringinspect",
        name: "字符串检查器",
        subtitle: "查看字符串长度、字数、行数与 Unicode 编码",
        icon: "magnifyingglass",
        category: .inspector,
        keywords: ["String", "Inspector", "Unicode", "字符"]
    ) {
        StringInspectView()
    }
}

struct StringInspectView: View {
    @State private var input = ""

    private static let codePointDisplayLimit = 500

    private var stats: StringInspectStats {
        StringInspectLogic.stats(of: input)
    }

    private var transformations: StringTransformations? {
        try? StringInspectLogic.transformations(of: input)
    }

    private var codePoints: [CodePointInfo] {
        StringInspectLogic.codePoints(of: input)
    }

    private var visibleCodePoints: [CodePointInfo] {
        Array(codePoints.prefix(Self.codePointDisplayLimit))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ToolSectionTitle("Input")
            MonospaceTextEditor(placeholder: "输入或粘贴文本...", text: $input, minHeight: 130)

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
            }

            if input.isEmpty {
                Text("输入文本后实时统计字符、字节、词数、行数、句子数与 Unicode 码点。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                statsSection
                Divider()
                transformSection
                Divider()
                codePointSection
            }
        }
    }

    // MARK: - 统计

    private var statsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ToolSectionTitle("Stats")
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                statRow("Characters", stats.characterCount)
                statRow("UTF-8 Bytes", stats.utf8ByteCount)
                statRow("UTF-16 Code Units", stats.utf16CodeUnitCount)
                statRow("Unicode Code Points", stats.unicodeScalarCount)
                statRow("Words", stats.wordCount)
                statRow("Lines", stats.lineCount)
                statRow("Sentences", stats.sentenceCount)
            }
            .textSelection(.enabled)
        }
    }

    private func statRow(_ label: String, _ value: Int) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(String(value))
                .font(.system(.body, design: .monospaced))
        }
    }

    // MARK: - 文本变换

    private var transformSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ToolSectionTitle("Transformations")
            if let transformations {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    transformRow("Reversed", transformations.reversed)
                    transformRow("Uppercase", transformations.uppercased)
                    transformRow("Lowercase", transformations.lowercased)
                    transformRow("URL Encoded", transformations.urlEncoded)
                    transformRow("Base64", transformations.base64)
                }
            } else {
                ErrorBanner(message: StringInspectError.encodingFailed.localizedDescription)
            }
        }
    }

    private func transformRow(_ label: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value.isEmpty ? " " : value)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
            CopyButton(text: value)
        }
    }

    // MARK: - 码点列表

    private var codePointSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ToolSectionTitle("Code Points (\(codePoints.count))")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(visibleCodePoints) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(String(format: "%4d", item.index))
                                .foregroundStyle(.secondary)
                            Text(item.unicode)
                                .frame(width: 84, alignment: .leading)
                            Text("'\(visibleCharacter(item.character))'")
                                .frame(minWidth: 36, alignment: .leading)
                            Text("UTF-8: \(item.utf8Hex)")
                                .foregroundStyle(.secondary)
                        }
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                    }
                    if codePoints.count > Self.codePointDisplayLimit {
                        Text("… 仅显示前 \(Self.codePointDisplayLimit) 个，共 \(codePoints.count) 个")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            .frame(minHeight: 140, maxHeight: 240)
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
        }
    }

    private func visibleCharacter(_ text: String) -> String {
        switch text {
        case "\n": return "⏎"
        case "\r": return "␍"
        case "\t": return "⇥"
        case " ": return "␣"
        default: return text
        }
    }
}
