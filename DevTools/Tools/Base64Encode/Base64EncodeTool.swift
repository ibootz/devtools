import SwiftUI

enum Base64EncodeTool {
    static let tool = Tool(
        id: "base64encode",
        name: "Base64 字符串编解码",
        subtitle: "对字符串进行 Base64 编码或解码",
        icon: "textformat.abc",
        category: .encoder,
        keywords: ["Base64", "Encode", "Decode", "编码"]
    ) {
        Base64EncodeView()
    }
}

struct Base64EncodeView: View {
    private struct Settings: Equatable {
        var isEncoding = true
        var options = Base64EncodeOptions(variant: .standard, includePadding: true, wrapAt76: false)
    }

    @State private var settings = Settings()

    var body: some View {
        TextConversionView(
            inputPlaceholder: settings.isEncoding
                ? "输入要编码的文本"
                : "SGVsbG8sIFdvcmxkIQ==",
            settings: settings,
            skipsBlank: false
        ) { input, settings in
            settings.isEncoding
                ? Base64EncodeLogic.encode(input, options: settings.options)
                : try Base64EncodeLogic.decode(input)
        } options: {
            ModePicker("方向", selection: $settings.isEncoding, options: [(true, "编码"), (false, "解码")])
            if settings.isEncoding {
                OptionField("字母表") {
                    Picker("字母表", selection: $settings.options.variant) {
                        ForEach(Base64EncodeVariant.allCases) { Text($0.title).tag($0) }
                    }
                }
                Toggle("包含填充 (=)", isOn: $settings.options.includePadding)
                Toggle("每 76 字符换行", isOn: $settings.options.wrapAt76)
            }
        }
    }
}
