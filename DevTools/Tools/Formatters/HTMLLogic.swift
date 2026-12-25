import Foundation

/// HTML 美化 / 压缩逻辑。
/// 美化：标签换行并按嵌套缩进，`pre` / `textarea` / `script` / `style` 内容原样保留。
/// 压缩：去掉注释与元素间空白，文本内连续空白折叠为单个空格。
enum HTMLLogic {

    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try MarkupPrinter.beautify(input, mode: .html, options: options)
    }

    static func minify(_ input: String) throws -> String {
        try MarkupPrinter.minify(input, mode: .html)
    }
}
