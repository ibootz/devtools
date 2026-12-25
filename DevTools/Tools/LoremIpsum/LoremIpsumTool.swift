import SwiftUI

enum LoremIpsumTool {
    static let tool = Tool(
        id: "loremipsum",
        name: "Lorem Ipsum 生成器",
        subtitle: "生成 Lorem Ipsum 段落、句子与单词",
        icon: "text.alignleft",
        category: .generator,
        keywords: ["Lorem", "Ipsum", "占位", "随机"]
    ) {
        LoremIpsumView()
    }
}

struct LoremIpsumView: View {
    @State private var kind: LoremUnit = .paragraphs
    @State private var count: Int = 3
    @State private var startWithLoremIpsum = true
    @State private var seedText = ""
    @State private var output = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolSectionTitle("选项")

            HStack(spacing: 16) {
                Picker("类型", selection: $kind) {
                    ForEach(LoremUnit.allCases) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 340)

                Stepper("数量：\(count)", value: $count, in: LoremIpsumLogic.minCount...LoremIpsumLogic.maxCount)
            }

            if kind.supportsLoremPrefix {
                Toggle("以 Lorem ipsum 开头", isOn: $startWithLoremIpsum)
                    .toggleStyle(.checkbox)
            }

            HStack(spacing: 8) {
                Text("随机种子")
                TextField("留空则随机", text: $seedText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: 240)
                Button("换一个种子") {
                    seedText = String(LoremIpsumLogic.randomSeed())
                }
                Spacer()
                Button("生成") { generate() }
            }

            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }

            HStack {
                ToolSectionTitle("结果")
                Spacer()
                CopyButton(text: output)
            }
            OutputBox(text: output, minHeight: 220)
        }
        .onAppear {
            if seedText.isEmpty {
                seedText = String(LoremIpsumLogic.randomSeed())
            }
            generate()
        }
        .onChange(of: kind) { _, _ in generate() }
        .onChange(of: count) { _, _ in generate() }
        .onChange(of: startWithLoremIpsum) { _, _ in generate() }
        .onChange(of: seedText) { _, _ in generate() }
    }

    private func generate() {
        let trimmed = seedText.trimmingCharacters(in: .whitespacesAndNewlines)
        var seed: UInt64?
        if trimmed.isEmpty {
            seed = nil
        } else if let value = UInt64(trimmed) {
            seed = value
        } else {
            output = ""
            errorMessage = "随机种子必须是非负整数（0～\(UInt64.max)）"
            return
        }

        do {
            let options = LoremOptions(
                kind: kind,
                count: count,
                startWithLoremIpsum: startWithLoremIpsum,
                seed: seed
            )
            output = try LoremIpsumLogic.generate(options)
            errorMessage = nil
        } catch {
            output = ""
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
