import SwiftUI

enum JSONFormatterTool {
    static let tool = Tool(
        id: "jsonformatter",
        name: "JSON 格式化/校验",
        subtitle: "美化、压缩、排序并校验 JSON",
        icon: "curlybraces",
        category: .formatter,
        keywords: ["JSON", "Format", "Validate", "Beautify", "Minify"]
    ) {
        JSONFormatterView()
    }
}

struct JSONFormatterView: View {
    private struct Settings: Equatable {
        var isMinifying = false
        var options = JSONFormatterLogic.Options(indentStyle: .twoSpaces, sortKeys: false, escapeNonASCII: false)
    }

    private struct Report: Sendable {
        var conversion = TextConversion.empty
        var summary: String?
    }

    @State private var input = ""
    @State private var settings = Settings()
    @State private var report = BackgroundValue(Report())

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            OptionBar {
                ModePicker("操作", selection: $settings.isMinifying, options: [(false, "美化"), (true, "压缩")])
                if !settings.isMinifying {
                    OptionField("缩进") {
                        Picker("缩进", selection: $settings.options.indentStyle) {
                            ForEach(JSONFormatterLogic.IndentStyle.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                Toggle("按键名排序", isOn: $settings.options.sortKeys)
                Toggle("转义非 ASCII 字符", isOn: $settings.options.escapeNonASCII)
            }
            ToolSplit {
                CodeInput("JSON", text: $input, placeholder: "{\"name\": \"DevTools\", \"version\": 1}")
                CodeOutput(
                    settings.isMinifying ? "压缩结果" : "美化结果",
                    text: report.value.conversion.output,
                    placeholder: "校验并格式化后的 JSON 会实时显示在这里",
                    error: report.value.conversion.error,
                    status: report.value.summary,
                    isUpdating: report.isUpdating
                )
            }
        }
        .onChange(of: input) { recompute() }
        .onChange(of: settings) { recompute() }
    }

    private func recompute() {
        report.update(size: input.utf8.count) { [input, settings] in
            let conversion = TextConversion(input: input) {
                settings.isMinifying
                    ? try JSONFormatterLogic.minify($0, options: settings.options)
                    : try JSONFormatterLogic.format($0, options: settings.options)
            }
            let summary = conversion.output.isEmpty ? nil : try? JSONFormatterLogic.validate(input).summary
            return Report(conversion: conversion, summary: summary)
        }
    }
}
