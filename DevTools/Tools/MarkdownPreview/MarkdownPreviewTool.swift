import SwiftUI
import WebKit

enum MarkdownPreviewTool {
    static let tool = Tool(
        id: "markdownpreview",
        name: "Markdown 预览",
        subtitle: "将 Markdown 渲染为 HTML 预览",
        icon: "doc.richtext",
        category: .inspector,
        keywords: ["Markdown", "Preview", "预览"]
    ) {
        MarkdownPreviewView()
    }
}

struct MarkdownPreviewView: View {
    @State private var source = """
    # Markdown 预览

    在下方编辑 **Markdown** 源码，预览会自动刷新。

    - 支持标题、列表、引用、代码块
    - 支持 `行内代码`、[链接](https://example.com) 与图片
    """

    @State private var showHTMLSource = false

    private var htmlDocument: String {
        MarkdownPreviewLogic.toHTMLDocument(source)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ToolSectionTitle("Markdown 源码")
            MonospaceTextEditor(placeholder: "输入 Markdown 源码...", text: $source, minHeight: 220)
            HStack(spacing: 8) {
                PasteButton(text: $source)
                CopyButton(text: source)
                Button("Clear") { source = "" }
                Spacer()
                Toggle("显示 HTML 源码", isOn: $showHTMLSource)
                    .toggleStyle(.checkbox)
            }

            if showHTMLSource {
                ToolSectionTitle("HTML 源码")
                OutputBox(text: MarkdownPreviewLogic.toHTML(source), minHeight: 120, placeholder: "（空）")
                HStack {
                    Spacer()
                    CopyButton(text: MarkdownPreviewLogic.toHTML(source))
                }
            }

            ToolSectionTitle("预览")
            MarkdownPreviewWebView(html: htmlDocument)
                .frame(minHeight: 300)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
        }
    }
}

/// 把 WKWebView 包装给 SwiftUI；仅在渲染出的 HTML 文档变化时重新 loadHTMLString。
struct MarkdownPreviewWebView: NSViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.lastHTML != html else { return }
        context.coordinator.lastHTML = html
        webView.loadHTMLString(html, baseURL: nil)
    }

    final class Coordinator {
        var lastHTML: String?
    }
}
