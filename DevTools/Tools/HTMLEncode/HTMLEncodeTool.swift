import SwiftUI

enum HTMLEncodeTool {
    static let tool = Tool(
        id: "htmlencode",
        name: "HTML 实体编解码",
        subtitle: "对字符串中的 HTML 实体进行编码或解码",
        icon: "chevron.left.forwardslash.chevron.right",
        category: .encoder,
        keywords: ["HTML", "Entity", "Escape", "实体"]
    ) {
        HTMLEncodeView()
    }
}

struct HTMLEncodeView: View {
    private struct Settings: Equatable {
        var isEncoding = true
        var options = HTMLEncodeOptions(encodeNonASCII: false, useNamedReferences: true, useDecimalFormat: false)
    }

    @State private var settings = Settings()

    var body: some View {
        TextConversionView(
            inputPlaceholder: settings.isEncoding
                ? "输入包含 < > & \" ' 的文本"
                : "输入包含 &amp; &#x4E2D; 等实体的文本",
            settings: settings,
            skipsBlank: false
        ) { input, settings in
            settings.isEncoding
                ? HTMLEncodeLogic.encode(input, options: settings.options)
                : HTMLEncodeLogic.decode(input)
        } options: {
            ModePicker("方向", selection: $settings.isEncoding, options: [(true, "编码"), (false, "解码")])
            if settings.isEncoding {
                Toggle("编码非 ASCII 字符", isOn: $settings.options.encodeNonASCII)
                Toggle("使用命名实体（&copy;）", isOn: $settings.options.useNamedReferences)
                Toggle("十进制数字实体（&#20013;）", isOn: $settings.options.useDecimalFormat)
            }
        }
    }
}
