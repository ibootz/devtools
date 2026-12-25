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
    @State private var length = 16
    @State private var count = 1
    @State private var useUppercase = true
    @State private var useLowercase = true
    @State private var useDigits = true
    @State private var useSymbols = false
    @State private var includeCustom = false
    @State private var customCharacters = ""
    @State private var excludeConfusing = false
    @State private var requireAtLeastOne = false
    @State private var seedText = ""

    @State private var result: RandomStringResult?
    @State private var errorMessage: String?

    private var categories: Set<RandomCharacterCategory> {
        var set: Set<RandomCharacterCategory> = []
        if useUppercase { set.insert(.uppercase) }
        if useLowercase { set.insert(.lowercase) }
        if useDigits { set.insert(.digits) }
        if useSymbols { set.insert(.symbols) }
        return set
    }

    private var options: RandomStringOptions {
        var options = RandomStringOptions()
        options.length = length
        options.count = count
        options.categories = categories
        options.includeCustomCharacters = includeCustom
        options.customCharacters = customCharacters
        options.excludeConfusingCharacters = excludeConfusing
        options.requireAtLeastOnePerCategory = requireAtLeastOne
        options.seed = UInt64(seedText.trimmingCharacters(in: .whitespacesAndNewlines))
        return options
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolSectionTitle("选项")

            HStack(spacing: 16) {
                Stepper("长度：\(length)", value: $length, in: 1...256)
                Stepper("数量：\(count)", value: $count, in: 1...100)
            }

            HStack(spacing: 16) {
                Toggle("大写字母 (A-Z)", isOn: $useUppercase)
                Toggle("小写字母 (a-z)", isOn: $useLowercase)
                Toggle("数字 (0-9)", isOn: $useDigits)
                Toggle("符号", isOn: $useSymbols)
            }
            .toggleStyle(.checkbox)

            HStack(spacing: 16) {
                Toggle("排除易混淆字符 (0 O o 1 l I |)", isOn: $excludeConfusing)
                Toggle("每类至少一个", isOn: $requireAtLeastOne)
            }
            .toggleStyle(.checkbox)

            VStack(alignment: .leading, spacing: 6) {
                Toggle("使用自定义字符集", isOn: $includeCustom)
                    .toggleStyle(.checkbox)
                if includeCustom {
                    TextField("输入自定义字符（重复字符会自动去重）", text: $customCharacters)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                }
            }

            HStack(spacing: 8) {
                Text("随机种子")
                TextField("留空则随机", text: $seedText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: 240)
                Button("换一个种子") {
                    seedText = String(RandomStringGeneratorLogic.randomSeed())
                }
                Spacer()
                Button("生成") { regenerate() }
            }

            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            if let result {
                Text(infoText(result))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                ToolSectionTitle("结果")
                Spacer()
                CopyButton(text: result?.strings.joined(separator: "\n") ?? "")
            }
            OutputBox(
                text: result?.strings.joined(separator: "\n") ?? "",
                minHeight: 140,
                placeholder: "生成结果"
            )
        }
        .onAppear {
            if seedText.isEmpty {
                seedText = String(RandomStringGeneratorLogic.randomSeed())
            }
            regenerate()
        }
        .onChange(of: options) { _, _ in regenerate() }
        .onChange(of: seedText) { _, _ in regenerate() }
    }

    private func regenerate() {
        let trimmed = seedText.trimmingCharacters(in: .whitespacesAndNewlines)
        var current = options
        if trimmed.isEmpty {
            current.seed = nil
        } else {
            guard let seed = UInt64(trimmed) else {
                result = nil
                errorMessage = "随机种子必须是非负整数（0～\(UInt64.max)）"
                return
            }
            current.seed = seed
        }
        do {
            result = try RandomStringGeneratorLogic.generate(current)
            errorMessage = nil
        } catch {
            result = nil
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func infoText(_ result: RandomStringResult) -> String {
        let bits = String(format: "%.1f", result.entropyBits)
        return "字符池 \(result.poolSize) 个字符，每条熵 ≈ \(bits) bits，共 \(count) 条"
    }
}
