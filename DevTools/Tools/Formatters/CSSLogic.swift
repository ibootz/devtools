import Foundation

/// CSS 美化 / 压缩逻辑（不支持 `//` 行注释）。
enum CSSLogic {
    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try CSSStyleEngine.beautify(input, options: options, lineComments: false)
    }

    static func minify(_ input: String) throws -> String {
        try CSSStyleEngine.minify(input, lineComments: false)
    }
}
