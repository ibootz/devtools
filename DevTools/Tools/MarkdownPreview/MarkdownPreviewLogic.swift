import Foundation

/// Markdown 预览的纯逻辑：自写的 Markdown → HTML 转换器（无第三方依赖）。
///
/// 按 CommonMark 0.31 解析：ATX 与 Setext 标题、粗体、斜体、行内代码、围栏与缩进代码块、
/// 引用（可嵌套）、无序/有序列表（含嵌套）、水平线、链接（含引用式）、图片、自动链接、硬换行、
/// 实体与反斜杠转义；另外识别裸 URL。
///
/// 与 CommonMark 的有意差异：源码里的 HTML 标签一律转义成文字；`javascript:` 等能执行脚本的链接不输出地址。
enum MarkdownPreviewLogic {

    // MARK: - Public API

    /// 把 Markdown 文本转换为 HTML 片段。
    static func toHTML(_ markdown: String) -> String {
        var parser = MarkdownBlockParser(FormatterText.bytes(markdown))
        parser.parse()
        var renderer = MarkdownRenderer(blocks: parser.blocks, references: parser.references)
        return renderer.render()
    }

    /// 把 Markdown 文本转换为带基础样式的完整 HTML 文档。
    static func toHTMLDocument(_ markdown: String, title: String = "Markdown Preview") -> String {
        let body = toHTML(markdown)
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escapeHTMLText(title))</title>
        <style>
        \(baseCSS)
        </style>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    /// 完整 HTML 文档使用的基础样式。
    static let baseCSS = """
    :root { color-scheme: light dark; }
    body { font-family: -apple-system, BlinkMacSystemFont, "Helvetica Neue", "PingFang SC", sans-serif; line-height: 1.6; margin: 24px; color: #1d1d1f; background: #ffffff; }
    h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.2em 0 0.5em; }
    h1 { font-size: 2em; border-bottom: 1px solid #e5e5e5; padding-bottom: 0.3em; }
    h2 { font-size: 1.5em; border-bottom: 1px solid #e5e5e5; padding-bottom: 0.2em; }
    p { margin: 0.6em 0; }
    a { color: #0a66c2; text-decoration: none; }
    a:hover { text-decoration: underline; }
    code { font-family: "SF Mono", Menlo, Monaco, monospace; background: #f5f5f7; padding: 0.15em 0.35em; border-radius: 4px; font-size: 0.9em; }
    pre { background: #f5f5f7; padding: 12px; border-radius: 6px; overflow-x: auto; }
    pre code { background: transparent; padding: 0; font-size: 0.9em; }
    blockquote { border-left: 4px solid #d0d0d5; margin: 0.8em 0; padding: 0.1em 1em; color: #555555; }
    ul, ol { padding-left: 1.8em; margin: 0.5em 0; }
    li { margin: 0.2em 0; }
    hr { border: none; border-top: 1px solid #e5e5e5; margin: 1.5em 0; }
    img { max-width: 100%; }
    @media (prefers-color-scheme: dark) {
      body { color: #e6e6e8; background: #262626; }
      a { color: #6cb0ff; }
      code, pre, th { background: #333336; }
      h1, h2, hr, table, th, td, blockquote { border-color: #48484c; }
      blockquote { color: #a8a8ad; }
    }
    """

    // MARK: - HTML 转义

    static func escapeHTMLText(_ text: String) -> String {
        var out: [UInt8] = []
        out.reserveCapacity(text.utf8.count)
        for byte in text.utf8 { MarkdownText.appendEscaped(byte, to: &out) }
        return String(decoding: out, as: UTF8.self)
    }
}
