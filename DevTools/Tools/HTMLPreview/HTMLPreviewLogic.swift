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
    /// - 已是完整文档（以 `<!DOCTYPE` 开头或含有 `<html>` 标签）时原样返回，缺少 `charset` 声明则补上 `<meta charset="utf-8">`；
    /// - HTML 片段包装成带 UTF-8 声明与 viewport 的完整文档。
    static func prepareHTML(_ source: String) -> String {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return placeholderDocument }

        let bytes = FormatterText.bytes(trimmed)
        let doctypeEnd = MarkupTagScanner.doctypeEnd(bytes)
        var htmlEnd: Int?
        var headEnd: Int?
        var scanner = MarkupTagScanner(bytes, isHTML: true)
        while let tag = scanner.next() {
            switch tag.name {
            case "html": htmlEnd = htmlEnd ?? tag.range.upperBound
            case "head": headEnd = headEnd ?? tag.range.upperBound
            case "meta" where declaresCharset(tag) && (doctypeEnd != nil || htmlEnd != nil): return trimmed
            default: break
            }
        }
        guard doctypeEnd != nil || htmlEnd != nil else {
            return documentHeader + "\n<body>\n" + trimmed + "\n</body>\n</html>"
        }
        // 声明只能放在 DOCTYPE 之后，放在它前面浏览器会退回怪异模式。
        let position = headEnd ?? htmlEnd ?? doctypeEnd ?? 0
        return String(decoding: bytes[..<position], as: UTF8.self) + "\n<meta charset=\"utf-8\">\n"
            + String(decoding: bytes[position...], as: UTF8.self)
    }

    /// `<meta charset="…">` 或 `<meta http-equiv="Content-Type" content="…; charset=…">`。
    private static func declaresCharset(_ tag: MarkupTagScanner.Tag) -> Bool {
        if tag.attribute("charset") != nil { return true }
        return tag.attribute("http-equiv")?.lowercased() == "content-type"
            && tag.attribute("content")?.lowercased().contains("charset") == true
    }
}
