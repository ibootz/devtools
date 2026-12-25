import Foundation

/// HTML 预览的纯逻辑：把用户输入的源码整理成可直接交给 WKWebView 的完整 HTML 文档。
enum HTMLPreviewLogic {
    private static let documentHeader = """
    <!DOCTYPE html>
    <html>
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>HTML Preview</title>
    </head>
    """

    /// 空输入时使用的占位文档。
    static let placeholderDocument = documentHeader + "\n<body></body>\n</html>"

    /// 整理 HTML 源码：
    /// - 空白输入返回占位文档；
    /// - 已是完整文档（以 `<!DOCTYPE` 开头或包含 `<html`）时原样返回，缺少 `charset` 声明则补上 `<meta charset="utf-8">`；
    /// - HTML 片段包装成带 UTF-8 声明与 viewport 的完整文档。
    static func prepareHTML(_ source: String) -> String {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return placeholderDocument }

        let lower = trimmed.lowercased()
        let isFullDocument = lower.hasPrefix("<!doctype") || lower.contains("<html")
        if isFullDocument {
            if lower.contains("charset") {
                return trimmed
            }
            return injectingCharset(into: trimmed)
        }
        return documentHeader + "\n<body>\n" + trimmed + "\n</body>\n</html>"
    }

    /// 在缺少 `charset` 声明的完整文档里补上 UTF-8 声明。
    private static func injectingCharset(into document: String) -> String {
        let meta = "<meta charset=\"utf-8\">"
        if let headRange = document.range(
            of: #"<head(\s[^>]*)?>"#,
            options: [.regularExpression, .caseInsensitive]
        ) {
            return String(document[..<headRange.upperBound]) + "\n" + meta + "\n" + String(document[headRange.upperBound...])
        }
        if let htmlRange = document.range(
            of: #"<html(\s[^>]*)?>"#,
            options: [.regularExpression, .caseInsensitive]
        ) {
            return String(document[..<htmlRange.upperBound]) + "\n" + meta + "\n" + String(document[htmlRange.upperBound...])
        }
        return meta + "\n" + document
    }
}
