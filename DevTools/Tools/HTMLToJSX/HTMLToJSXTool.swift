import SwiftUI

enum HTMLToJSXTool {
    static let tool = Tool(
        id: "html2jsx",
        name: "HTML 转 JSX",
        subtitle: "将 HTML 转换为 React JSX",
        icon: "atom",
        category: .converter,
        keywords: ["HTML", "JSX", "React"]
    ) {
        HTMLToJSXView()
    }
}

struct HTMLToJSXView: View {
    @State private var input = ""
    @State private var indent = "  "

    private var conversion: (output: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", nil)
        }
        do {
            let output = try HTMLToJSXLogic.convert(input, options: HTMLToJSXOptions(indent: indent))
            return (output, nil)
        } catch {
            return ("", error.localizedDescription)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle("Input HTML")
            MonospaceTextEditor(
                placeholder: "<div class=\"container\" style=\"color: red\">Hello</div>",
                text: $input,
                minHeight: 180
            )

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                Picker("缩进", selection: $indent) {
                    Text("2 空格").tag("  ")
                    Text("4 空格").tag("    ")
                    Text("Tab").tag("\t")
                }
                .frame(maxWidth: 220)
            }

            if let error = conversion.error {
                ErrorBanner(message: error)
            }

            HStack {
                ToolSectionTitle("Output JSX")
                Spacer()
                CopyButton(text: conversion.output)
            }
            OutputBox(text: conversion.output, minHeight: 200, placeholder: "JSX 输出")
        }
    }
}
