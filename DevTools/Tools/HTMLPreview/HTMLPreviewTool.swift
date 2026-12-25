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
    <p>编辑 HTML 源码，预览会实时刷新。</p>
    <ul>
      <li>支持完整文档，也支持 HTML 片段</li>
      <li>中文内容自动使用 UTF-8 编码</li>
    </ul>
    """
    /// 停止输入后再刷新预览，避免逐键重新加载页面。
    @State private var document = BackgroundValue("", syncLimit: 0, debounce: .milliseconds(200))

    var body: some View {
        ToolSplit {
            CodeInput("HTML", text: $source, placeholder: "输入 HTML 源码")
            Panel("预览") {
                WebPreview(html: document.value)
                    .frame(minHeight: Theme.panelMinHeight)
            }
        }
        .onChange(of: source, initial: true) {
            document.update(size: source.utf8.count) { [source] in HTMLPreviewLogic.prepareHTML(source) }
        }
    }
}
