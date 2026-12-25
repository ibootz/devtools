import SwiftUI

enum ASCII2HexTool {
    static let tool = Tool(
        id: "ascii2hex",
        name: "ASCII 转 Hex",
        subtitle: "将 ASCII 文本转换为十六进制字符串",
        icon: "arrow.left.circle",
        category: .converter,
        keywords: ["ASCII", "Hex", "转换"]
    ) {
        ASCII2HexView()
    }
}

struct ASCII2HexView: View {
    @State private var options = ASCII2HexOptions(separator: .space, letterCase: .uppercase)

    var body: some View {
        TextConversionView(
            inputTitle: "文本",
            inputPlaceholder: "输入文本，按 UTF-8 字节转换为十六进制",
            outputTitle: "十六进制",
            settings: options,
            skipsBlank: false
        ) { input, options in
            ASCII2HexLogic.encode(input, options: options)
        } options: {
            OptionField("分隔符") {
                Picker("分隔符", selection: $options.separator) {
                    ForEach(ASCII2HexSeparator.allCases) { Text($0.title).tag($0) }
                }
            }
            OptionField("大小写") {
                Picker("大小写", selection: $options.letterCase) {
                    ForEach(ASCII2HexCase.allCases) { Text($0.title).tag($0) }
                }
            }
        }
    }
}
