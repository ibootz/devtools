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
    private struct Report: Sendable {
        let stats: StringInspectStats
        let transformations: StringTransformations?
        let codePoints: [CodePointInfo]
    }

    nonisolated private static let codePointDisplayLimit = 500

    @State private var input = ""
    @State private var report = BackgroundValue<Report?>(nil)

    var body: some View {
        ToolSplit {
            CodeInput("文本", text: $input, placeholder: "输入或粘贴文本")
            VStack(spacing: Theme.Spacing.regular) {
                ResultPanel(
                    title: "统计",
                    items: report.value.map { Self.items(of: $0.stats) } ?? [],
                    emptyText: "输入文本后实时统计字符、字节、词数、行数与 Unicode 码点",
                    emptyImage: "textformat.123"
                )
                if let report = report.value {
                    if let transformations = report.transformations {
                        ResultPanel(title: "变换", items: Self.items(of: transformations))
                    }
                    codePointPanel(report)
                }
            }
        }
        .onChange(of: input) {
            report.update(size: input.utf8.count) { [input] in
                guard !input.isEmpty else { return nil }
                return Report(
                    stats: StringInspectLogic.stats(of: input),
                    transformations: try? StringInspectLogic.transformations(of: input),
                    codePoints: Self.leadingCodePoints(of: input)
                )
            }
        }
    }

    /// 只取要显示的那一段来分析，大文本不必逐个展开。
    nonisolated private static func leadingCodePoints(of input: String) -> [CodePointInfo] {
        var head = String.UnicodeScalarView()
        head.append(contentsOf: input.unicodeScalars.prefix(codePointDisplayLimit))
        return StringInspectLogic.codePoints(of: String(head))
    }

    private static func items(of stats: StringInspectStats) -> [ResultItem] {
        [
            ResultItem("字符", String(stats.characterCount)),
            ResultItem("UTF-8 字节", String(stats.utf8ByteCount)),
            ResultItem("UTF-16 码元", String(stats.utf16CodeUnitCount)),
            ResultItem("Unicode 码点", String(stats.unicodeScalarCount)),
            ResultItem("词", String(stats.wordCount)),
            ResultItem("行", String(stats.lineCount)),
            ResultItem("句子", String(stats.sentenceCount)),
        ]
    }

    private static func items(of value: StringTransformations) -> [ResultItem] {
        [
            ResultItem("反转", value.reversed),
            ResultItem("大写", value.uppercased),
            ResultItem("小写", value.lowercased),
            ResultItem("URL 编码", value.urlEncoded),
            ResultItem("Base64", value.base64),
        ]
    }

    private func codePointPanel(_ report: Report) -> some View {
        let total = report.stats.unicodeScalarCount
        let isTruncated = total > Self.codePointDisplayLimit
        return Panel("码点", caption: isTruncated ? "仅显示前 \(Self.codePointDisplayLimit) 个，共 \(total) 个" : "\(total) 个") {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(report.codePoints) { item in
                        HStack(spacing: Theme.Spacing.regular) {
                            Text(String(item.index)).foregroundStyle(.tertiary).frame(width: 32, alignment: .trailing)
                            Text(Self.visible(item.character)).frame(width: 28)
                            Text(item.unicode).frame(width: 74, alignment: .leading)
                            Text(item.utf8Hex).foregroundStyle(.secondary)
                        }
                        .font(.system(size: 11.5, design: .monospaced))
                    }
                }
                .textSelection(.enabled)
                .padding(Theme.Spacing.small)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 140, idealHeight: 200)
        }
    }

    private static func visible(_ text: String) -> String {
        switch text {
        case "\n": return "⏎"
        case "\r": return "␍"
        case "\t": return "⇥"
        case " ": return "␣"
        default: return text
        }
    }
}
