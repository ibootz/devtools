import SwiftUI

enum QuickTypeTool {
    static let tool = Tool(
        id: "quicktype",
        name: "JSON 转代码",
        subtitle: "将 JSON 转换为多种语言的类型定义",
        icon: "chevron.left.forwardslash.chevron.right",
        category: .converter,
        keywords: ["JSON", "Code", "QuickType", "类型"]
    ) {
        QuickTypeView()
    }
}

struct QuickTypeView: View {
    @State private var input = ""
    @State private var language: QuickTypeLanguage = .typescript
    @State private var rootName = "Root"

    private var conversion: (output: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", nil)
        }
        do {
            let output = try QuickTypeLogic.convert(
                input,
                options: QuickTypeOptions(rootName: rootName, language: language)
            )
            return (output, nil)
        } catch {
            return ("", error.localizedDescription)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle("Input JSON")
            MonospaceTextEditor(
                placeholder: "{\n  \"id\": 1,\n  \"name\": \"Alice\",\n  \"tags\": [\"swift\", \"macOS\"]\n}",
                text: $input,
                minHeight: 180
            )

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                Text("根类型名")
                    .foregroundStyle(.secondary)
                TextField("Root", text: $rootName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                Picker("目标语言", selection: $language) {
                    ForEach(QuickTypeLanguage.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .frame(maxWidth: 200)
            }

            if let error = conversion.error {
                ErrorBanner(message: error)
            }

            HStack {
                ToolSectionTitle("Output")
                Spacer()
                CopyButton(text: conversion.output)
            }
            OutputBox(text: conversion.output, minHeight: 240, placeholder: "类型定义输出")
        }
    }
}
