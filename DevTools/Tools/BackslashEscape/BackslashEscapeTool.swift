import SwiftUI

enum BackslashEscapeTool {
    static let tool = Tool(
        id: "backslash",
        name: "反斜杠转义/反转义",
        subtitle: "对字符串进行反斜杠转义或反转义",
        icon: "escape",
        category: .encoder,
        keywords: ["Backslash", "Escape", "Unescape", "转义"]
    ) {
        BackslashEscapeView()
    }
}

struct BackslashEscapeView: View {
    private struct Settings: Equatable {
        var isEncoding = true
        var options = BackslashEscapeOptions(escapeSlash: false, escapeUnicodeNonASCII: false)
    }

    @State private var settings = Settings()

    var body: some View {
        TextConversionView(
            inputPlaceholder: settings.isEncoding
                ? "输入包含换行、制表符、引号的文本"
                : "输入包含 \\n \\t \\\" \\u4E2D 等转义序列的文本",
            settings: settings,
            skipsBlank: false
        ) { input, settings in
            settings.isEncoding
                ? BackslashEscapeLogic.escape(input, options: settings.options)
                : try BackslashEscapeLogic.unescape(input)
        } options: {
            ModePicker("方向", selection: $settings.isEncoding, options: [(true, "转义"), (false, "还原")])
            if settings.isEncoding {
                Toggle("转义斜杠（\\/）", isOn: $settings.options.escapeSlash)
                Toggle("非 ASCII 字符转义为 \\uXXXX", isOn: $settings.options.escapeUnicodeNonASCII)
            }
        }
    }
}
