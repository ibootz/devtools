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
    private struct Rendered: Sendable {
        var fragment = ""
        var document = ""
    }

    @State private var source = """
    # Markdown 预览

    编辑 **Markdown** 源码，预览会自动刷新。

    - 支持标题、列表、引用、代码块
    - 支持 `行内代码`、[链接](https://example.com) 与图片
    """
    @State private var showsHTML = false
    @State private var rendered = BackgroundValue(Rendered(), syncLimit: 0, debounce: .milliseconds(120))

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            OptionBar {
                ModePicker("显示", selection: $showsHTML, options: [(false, "预览"), (true, "HTML 源码")])
            }
            ToolSplit {
                CodeInput("Markdown", text: $source, placeholder: "输入 Markdown 源码")
                if showsHTML {
                    CodeOutput("HTML 源码", text: rendered.value.fragment, isUpdating: rendered.isUpdating)
                } else {
                    Panel("预览") {
                        WebPreview(html: rendered.value.document, allowsJavaScript: false)
                            .frame(minHeight: Theme.panelMinHeight)
                    }
                }
            }
        }
        .onChange(of: source, initial: true) {
            rendered.update(size: source.utf8.count) { [source] in
                Rendered(
                    fragment: MarkdownPreviewLogic.toHTML(source),
                    document: MarkdownPreviewLogic.toHTMLDocument(source)
                )
            }
        }
    }
}
