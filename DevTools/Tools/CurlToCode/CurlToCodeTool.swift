import SwiftUI

enum CurlToCodeTool {
    static let tool = Tool(
        id: "curl2code",
        name: "cURL 转代码",
        subtitle: "将 cURL 命令转换为各语言的 HTTP 请求代码",
        icon: "terminal",
        category: .converter,
        keywords: ["cURL", "Code", "HTTP"]
    ) {
        CurlToCodeView()
    }
}

struct CurlToCodeView: View {
    @State private var input = ""
    @State private var language: CurlTargetLanguage = .swift

    private var conversion: (output: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", nil)
        }
        do {
            let output = try CurlToCodeLogic.convert(input, to: language)
            return (output, nil)
        } catch {
            return ("", error.localizedDescription)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle("Input cURL")
            MonospaceTextEditor(
                placeholder: "curl -X POST 'https://api.example.com/items' -H 'Content-Type: application/json' -d '{\"name\":\"demo\"}'",
                text: $input,
                minHeight: 180
            )

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                Picker("目标语言", selection: $language) {
                    ForEach(CurlTargetLanguage.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .frame(maxWidth: 220)
            }

            if let error = conversion.error {
                ErrorBanner(message: error)
            }

            HStack {
                ToolSectionTitle("Output")
                Spacer()
                CopyButton(text: conversion.output)
            }
            OutputBox(text: conversion.output, minHeight: 240, placeholder: "代码输出")
        }
    }
}
