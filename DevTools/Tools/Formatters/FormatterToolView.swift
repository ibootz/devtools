import SwiftUI

/// 格式化工具的共享视图：输入即得结果，可在美化与压缩之间切换。
/// 各工具传入自己的纯逻辑函数复用本视图。
struct FormatterToolView: View {
    private struct Settings: Equatable {
        var isMinifying = false
        var indent = FormatterIndent.twoSpaces
    }

    let inputPlaceholder: String
    let beautify: @Sendable (String, FormatterOptions) throws -> String
    let minify: @Sendable (String) throws -> String

    @State private var settings = Settings()

    var body: some View {
        TextConversionView(
            inputTitle: "源码",
            inputPlaceholder: inputPlaceholder,
            outputTitle: settings.isMinifying ? "压缩结果" : "美化结果",
            settings: settings
        ) { [beautify, minify] input, settings in
            settings.isMinifying
                ? try minify(input)
                : try beautify(input, FormatterOptions(indent: settings.indent))
        } options: {
            ModePicker("操作", selection: $settings.isMinifying, options: [(false, "美化"), (true, "压缩")])
            if !settings.isMinifying {
                IndentPicker(selection: $settings.indent)
            }
        }
    }
}

/// 缩进选择，各格式化与代码转换工具共用。
struct IndentPicker: View {
    @Binding var selection: FormatterIndent

    var body: some View {
        OptionField("缩进") {
            Picker("缩进", selection: $selection) {
                ForEach(FormatterIndent.allCases) { Text($0.title).tag($0) }
            }
        }
    }
}
