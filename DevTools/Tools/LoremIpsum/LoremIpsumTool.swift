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
    @State private var options = LoremOptions(kind: .paragraphs, count: 3, startWithLoremIpsum: true, seed: nil)
    @State private var seedText = ""
    @State private var output = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            OptionBar {
                ModePicker("类型", selection: $options.kind, options: LoremUnit.allCases.map { ($0, $0.title) })
                NumberField("数量", value: $options.count, range: LoremIpsumLogic.minCount...LoremIpsumLogic.maxCount)
                if options.kind.supportsLoremPrefix {
                    Toggle("以 Lorem ipsum 开头", isOn: $options.startWithLoremIpsum)
                }
                OptionField("固定种子") {
                    TextField("留空则每次随机", text: $seedText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 170)
                }
                .help("填同一个种子会得到同样的结果")
                Button { generate() } label: { Label("重新生成", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r")
                    .help("重新生成（⌘R）")
            }
            CodeOutput("占位文本", text: output, error: errorMessage)
        }
        .onAppear { if output.isEmpty { generate() } }
        .onChange(of: options) { generate() }
        .onChange(of: seedText) { generate() }
    }

    private func generate() {
        do {
            var options = options
            options.seed = try SeedInput.parse(seedText)
            output = try LoremIpsumLogic.generate(options)
            errorMessage = nil
        } catch {
            output = ""
            errorMessage = error.localizedDescription
        }
    }
}
