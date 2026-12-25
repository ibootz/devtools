import SwiftUI
import WebKit

enum HTMLPreviewTool {
    static let tool = Tool(
        id: "htmlpreview",
        name: "HTML 预览",
        subtitle: "实时渲染 HTML 源码为网页预览",
        icon: "safari",
        category: .inspector,
        keywords: ["HTML", "Preview", "预览"]
    ) {
        HTMLPreviewView()
    }
}

struct HTMLPreviewView: View {
    @State private var source = """
    <h1>Hello, HTML!</h1>
    <p>编辑上方 HTML 源码，下方预览会实时刷新。</p>
    <ul>
      <li>支持完整文档，也支持 HTML 片段</li>
      <li>中文内容自动使用 UTF-8 编码</li>
    </ul>
    """

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ToolSectionTitle("HTML 源码")
            MonospaceTextEditor(placeholder: "输入 HTML 源码...", text: $source, minHeight: 200)
            HStack(spacing: 8) {
                PasteButton(text: $source)
                CopyButton(text: source)
                Button("Clear") { source = "" }
                Spacer()
            }

            ToolSectionTitle("预览")
            HTMLPreviewWebView(html: HTMLPreviewLogic.prepareHTML(source))
                .frame(minHeight: 300)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
        }
    }
}

/// 把 WKWebView 包装给 SwiftUI；仅在 HTML 内容变化时重新 loadHTMLString。
struct HTMLPreviewWebView: NSViewRepresentable {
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
