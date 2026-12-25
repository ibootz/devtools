import SwiftUI

enum CertDecoderTool {
    static let tool = Tool(
        id: "certdecoder",
        name: "证书解码 (X.509)",
        subtitle: "解析 PEM 证书为可读文本",
        icon: "checkmark.seal",
        category: .encoder,
        keywords: ["Certificate", "X.509", "PEM", "证书"]
    ) {
        CertDecoderView()
    }
}

struct CertDecoderView: View {
    var body: some View {
        TextConversionView(
            inputTitle: "证书",
            inputPlaceholder: "-----BEGIN CERTIFICATE-----\n...\n-----END CERTIFICATE-----",
            outputTitle: "证书信息",
            settings: 0
        ) { input, _ in
            try CertDecoderLogic.decode(input.trimmingCharacters(in: .whitespacesAndNewlines)).text
        } options: {
            HintText("支持 PEM（多证书取首个）或 DER 的 Base64 文本；也可以把 .pem / .crt 文本文件拖进输入框")
        }
    }
}
