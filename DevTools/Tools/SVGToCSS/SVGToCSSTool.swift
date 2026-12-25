import SwiftUI

enum SVGToCSSTool {
    static let tool = Tool(
        id: "svg2css",
        name: "SVG 转 CSS",
        subtitle: "将 SVG 转换为 CSS 代码",
        icon: "square.on.square",
        category: .converter,
        keywords: ["SVG", "CSS", "转换"]
    ) {
        SVGToCSSView()
    }
}

struct SVGToCSSView: View {
    @State private var input = ""
    @State private var encoding: SVGToCSSOptions.Encoding = .urlEncoded
    @State private var includeRepeat = true
    @State private var includeSize = true
    @State private var selector = ""

    private var options: SVGToCSSOptions {
        SVGToCSSOptions(
            encoding: encoding,
            includeBackgroundRepeat: includeRepeat,
            includeBackgroundSize: includeSize,
            selector: selector
        )
    }

    private var conversion: (output: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", nil)
        }
        do {
            return (try SVGToCSSLogic.convert(input, options: options), nil)
        } catch {
            return ("", error.localizedDescription)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle("Input SVG")
            MonospaceTextEditor(
                placeholder: "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><path d=\"...\"/></svg>",
                text: $input,
                minHeight: 180
            )

            HStack(spacing: 12) {
                Picker("编码", selection: $encoding) {
                    ForEach(SVGToCSSOptions.Encoding.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)

                Toggle("background-repeat", isOn: $includeRepeat)
                    .toggleStyle(.checkbox)
                Toggle("background-size", isOn: $includeSize)
                    .toggleStyle(.checkbox)
            }

            HStack(spacing: 8) {
                TextField("CSS 选择器（可选，如 .icon）", text: $selector)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                PasteButton(text: $input)
                Button("Clear") { input = "" }
            }

            if let error = conversion.error {
                ErrorBanner(message: error)
            }

            HStack {
                ToolSectionTitle("Output CSS")
                Spacer()
                CopyButton(text: conversion.output)
            }
            OutputBox(text: conversion.output, minHeight: 180, placeholder: "CSS 输出")
        }
    }
}
