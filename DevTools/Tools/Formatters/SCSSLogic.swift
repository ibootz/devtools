import Foundation

/// SCSS 美化 / 压缩逻辑（支持 `//` 行注释、`$变量`、嵌套块、`@mixin` 与 `#{}` 插值）。
enum SCSSLogic {
    static func beautify(_ input: String, options: FormatterOptions = FormatterOptions()) throws -> String {
        try CSSStyleEngine.beautify(input, options: options, lineComments: true)
    }

    static func minify(_ input: String) throws -> String {
        try CSSStyleEngine.minify(input, lineComments: true)
    }
}
