import SwiftUI

/// 文本转换工具的共享视图：输入 → 转换 → 输出或错误，输入或选项变化时即时重算。
/// 选项状态留在各工具视图里，由 `convert` 捕获；选项控件放进 `options` 插槽。
struct TextConversionView<Options: View>: View {
    private let inputTitle: String
    private let inputPlaceholder: String
    private let inputMinHeight: CGFloat
    private let outputTitle: String
    private let outputPlaceholder: String
    private let outputMinHeight: CGFloat
    private let copyTitle: String
    private let convert: (String) throws -> String
    private let options: Options

    @State private var input = ""

    init(
        inputTitle: String,
        inputPlaceholder: String,
        inputMinHeight: CGFloat = 160,
        outputTitle: String,
        outputPlaceholder: String,
        outputMinHeight: CGFloat = 160,
        copyTitle: String = "Copy",
        convert: @escaping (String) throws -> String,
        @ViewBuilder options: () -> Options
    ) {
        self.inputTitle = inputTitle
        self.inputPlaceholder = inputPlaceholder
        self.inputMinHeight = inputMinHeight
        self.outputTitle = outputTitle
        self.outputPlaceholder = outputPlaceholder
        self.outputMinHeight = outputMinHeight
        self.copyTitle = copyTitle
        self.convert = convert
        self.options = options()
    }

    var body: some View {
        // 每次渲染只在这里转换一次。
        let result = TextConversion(input: input, convert: convert)
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle(inputTitle)
            MonospaceTextEditor(placeholder: inputPlaceholder, text: $input, minHeight: inputMinHeight)

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                CopyButton(text: result.output, title: copyTitle)
            }

            options

            if let error = result.error {
                ErrorBanner(message: error)
            }

            ToolSectionTitle(outputTitle)
            OutputBox(text: result.output, minHeight: outputMinHeight, placeholder: outputPlaceholder)
        }
    }
}
