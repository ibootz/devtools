import SwiftUI

enum URLEncodeTool {
    static let tool = Tool(
        id: "urlencode",
        name: "URL 编解码",
        subtitle: "对 URL 进行编码和解码",
        icon: "link",
        category: .encoder,
        keywords: ["URL", "Encode", "Decode", "RFC3986"]
    ) {
        URLEncodeView()
    }
}

struct URLEncodeView: View {
    private struct Settings: Equatable {
        var isEncoding = true
        var mode = URLEncodeMode.rfc3986
    }

    @State private var settings = Settings()

    var body: some View {
        TextConversionView(
            inputPlaceholder: settings.isEncoding
                ? "https://example.com/a b?x=1&y=中"
                : "%E4%B8%AD%E6%96%87",
            settings: settings,
            skipsBlank: false
        ) { input, settings in
            settings.isEncoding
                ? URLEncodeLogic.encode(input, mode: settings.mode)
                : try URLEncodeLogic.decode(input, mode: settings.mode)
        } options: {
            ModePicker("方向", selection: $settings.isEncoding, options: [(true, "编码"), (false, "解码")])
            OptionField("模式") {
                Picker("模式", selection: $settings.mode) {
                    ForEach(URLEncodeMode.allCases) { Text($0.title).tag($0) }
                }
            }
            HintText(hint)
        }
    }

    private var hint: String {
        switch (settings.isEncoding, settings.mode) {
        case (true, .rfc3986):
            return "只保留未保留字符 A-Z a-z 0-9 - . _ ~，其余按 UTF-8 字节编码为 %XX"
        case (true, .form):
            return "空格编码为 +，保留 A-Z a-z 0-9 * - . _，其余按 UTF-8 字节编码为 %XX"
        case (false, .rfc3986):
            return "解析 %XX 为字节；+ 按字面保留"
        case (false, .form):
            return "解析 %XX 为字节；+ 还原为空格"
        }
    }
}
