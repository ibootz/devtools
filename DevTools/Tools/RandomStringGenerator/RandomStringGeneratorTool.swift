import SwiftUI

enum RandomStringGeneratorTool {
    static let tool = Tool(
        id: "randomstringgenerator",
        name: "随机字符串生成器",
        subtitle: "按配置生成随机密码或随机字符串",
        icon: "shuffle",
        category: .generator,
        keywords: ["Random", "Password", "随机", "密码"]
    ) {
        RandomStringGeneratorView()
    }
}

struct RandomStringGeneratorView: View {
    @State private var options: RandomStringOptions = {
        var options = RandomStringOptions()
        options.length = 16
        options.count = 1
        options.categories = [.uppercase, .lowercase, .digits]
        return options
    }()
    @State private var seedText = ""
    @State private var result: RandomStringResult?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            OptionBar {
                NumberField("长度", value: $options.length, range: 1...256)
                NumberField("数量", value: $options.count, range: 1...100)
                Toggle("大写 A-Z", isOn: includes(.uppercase))
                Toggle("小写 a-z", isOn: includes(.lowercase))
                Toggle("数字 0-9", isOn: includes(.digits))
                Toggle("符号", isOn: includes(.symbols))
                Toggle("排除易混淆字符 (0 O o 1 l I |)", isOn: $options.excludeConfusingCharacters)
                Toggle("每类至少一个", isOn: $options.requireAtLeastOnePerCategory)
                Toggle("自定义字符集", isOn: $options.includeCustomCharacters)
                if options.includeCustomCharacters {
                    TextField("输入自定义字符，重复的自动去重", text: $options.customCharacters)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 240)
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
            CodeOutput("结果", text: result?.strings.joined(separator: "\n") ?? "", error: errorMessage)
            if let result {
                HintText("字符池 \(result.poolSize) 个字符，每条熵约 \(result.entropyBits.formatted(.number.precision(.fractionLength(1)))) 位")
            }
        }
        .onAppear { if result == nil { generate() } }
        .onChange(of: options) { generate() }
        .onChange(of: seedText) { generate() }
    }

    private func includes(_ category: RandomCharacterCategory) -> Binding<Bool> {
        Binding(
            get: { options.categories.contains(category) },
            set: { if $0 { options.categories.insert(category) } else { options.categories.remove(category) } }
        )
    }

    private func generate() {
        do {
            var options = options
            options.seed = try SeedInput.parse(seedText)
            result = try RandomStringGeneratorLogic.generate(options)
            errorMessage = nil
        } catch {
            result = nil
            errorMessage = error.localizedDescription
        }
    }
}
