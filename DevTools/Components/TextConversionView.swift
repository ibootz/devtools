import SwiftUI

/// 「输入 → 转换 → 输出或错误」工具的共享视图，输入或设置变化时自动重算，大文本在后台算。
///
/// 影响结果的选项合成一个 `settings` 值传入，`convert` 只依赖它的两个参数；
/// 选项控件放进 `options` 插槽，状态留在各工具视图里。
struct TextConversionView<Settings: Equatable & Sendable, Options: View>: View {
    private let inputTitle: String
    private let inputPlaceholder: String
    private let outputTitle: String
    private let outputPlaceholder: String
    private let settings: Settings
    private let skipsBlank: Bool
    private let convert: @Sendable (String, Settings) throws -> String
    private let options: Options

    @State private var input = ""
    @State private var result = BackgroundValue(TextConversion.empty)

    init(
        inputTitle: String = "输入",
        inputPlaceholder: String,
        outputTitle: String = "输出",
        outputPlaceholder: String = "结果会实时显示在这里",
        settings: Settings,
        skipsBlank: Bool = true,
        convert: @escaping @Sendable (String, Settings) throws -> String,
        @ViewBuilder options: () -> Options
    ) {
        self.inputTitle = inputTitle
        self.inputPlaceholder = inputPlaceholder
        self.outputTitle = outputTitle
        self.outputPlaceholder = outputPlaceholder
        self.settings = settings
        self.skipsBlank = skipsBlank
        self.convert = convert
        self.options = options()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            OptionBar { options }
            ToolSplit {
                CodeInput(inputTitle, text: $input, placeholder: inputPlaceholder)
                CodeOutput(
                    outputTitle,
                    text: result.value.output,
                    placeholder: outputPlaceholder,
                    error: result.value.error,
                    isUpdating: result.isUpdating
                )
            }
        }
        .onChange(of: input) { recompute() }
        .onChange(of: settings) { recompute() }
    }

    private func recompute() {
        result.update(size: input.utf8.count) { [input, settings, skipsBlank, convert] in
            TextConversion(input: input, skipsBlank: skipsBlank) { try convert($0, settings) }
        }
    }
}
