import SwiftUI

enum Hex2ASCIITool {
    static let tool = Tool(
        id: "hex2ascii",
        name: "Hex 转 ASCII",
        subtitle: "将十六进制字符串转换为 ASCII 文本",
        icon: "arrow.right.circle",
        category: .converter,
        keywords: ["Hex", "ASCII", "转换"]
    ) {
        Hex2ASCIIView()
    }
}

struct Hex2ASCIIView: View {
    var body: some View {
        TextConversionView(
            inputTitle: "十六进制",
            inputPlaceholder: "48 65 6C 6C 6F 或 0x48,0x65,0x6C,0x6C,0x6F",
            outputTitle: "文本",
            settings: 0
        ) { input, _ in
            try Hex2ASCIILogic.decode(input)
        } options: {
            HintText("支持空格、逗号、换行分隔与 0x 前缀；十六进制数字总数必须为偶数")
        }
    }
}
