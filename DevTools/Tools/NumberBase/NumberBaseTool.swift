import SwiftUI

enum NumberBaseTool {
    static let tool = Tool(
        id: "numberbase",
        name: "进制转换",
        subtitle: "在二进制、八进制、十进制、十六进制及任意进制间转换数字",
        icon: "number",
        category: .converter,
        keywords: ["Number", "Base", "Hex", "Binary", "进制"]
    ) {
        NumberBaseView()
    }
}

struct NumberBaseView: View {
    @State private var input = ""
    @State private var sourceBase = 10
    @State private var customBase = 16
    @State private var uppercase = false
    @State private var includePrefix = false
    @State private var groupSize = 0

    private var trimmedInput: String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var errorMessage: String? {
        guard !trimmedInput.isEmpty else { return nil }
        do {
            _ = try NumberBaseLogic.parse(input, base: sourceBase)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private var conversions: [BaseConversion] {
        guard !trimmedInput.isEmpty, errorMessage == nil else { return [] }
        return (try? NumberBaseLogic.convertAll(
            input,
            fromBase: sourceBase,
            uppercase: uppercase,
            groupSize: groupSize,
            groupSeparator: " ",
            includePrefix: includePrefix
        )) ?? []
    }

    private var customValue: String {
        guard !trimmedInput.isEmpty, errorMessage == nil else { return "" }
        return (try? NumberBaseLogic.convert(
            input,
            fromBase: sourceBase,
            toBase: customBase,
            uppercase: uppercase,
            groupSize: groupSize,
            groupSeparator: " ",
            includePrefix: includePrefix
        )) ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ToolSectionTitle("Input")

            TextField("请输入数字，如 255、0xff、1_000", text: $input)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))

            HStack(spacing: 12) {
                Picker("Input base", selection: $sourceBase) {
                    ForEach(NumberBaseLogic.minBase...NumberBaseLogic.maxBase, id: \.self) { base in
                        Text("\(NumberBaseLogic.baseName(base)) (\(base))").tag(base)
                    }
                }
                .frame(maxWidth: 240)

                PasteButton(text: $input)
                Button("Clear") { input = "" }
            }

            HStack(spacing: 16) {
                Toggle("Uppercase", isOn: $uppercase)
                    .toggleStyle(.checkbox)
                Toggle("Prefix (0b/0o/0x)", isOn: $includePrefix)
                    .toggleStyle(.checkbox)
                Picker("Group", selection: $groupSize) {
                    Text("No grouping").tag(0)
                    Text("Every 3 digits").tag(3)
                    Text("Every 4 digits").tag(4)
                }
                .labelsHidden()
                .frame(maxWidth: 170)
            }
            .font(.callout)

            if let errorMessage {
                ErrorBanner(message: errorMessage)
            } else if trimmedInput.isEmpty {
                Text("支持 2–36 进制、0b/0o/0x 前缀、下划线分隔与负号。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ToolSectionTitle("Result")
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(conversions) { item in
                        GridRow(alignment: .firstTextBaseline) {
                            Text("\(item.name) (\(item.base))")
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                            Text(item.value)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                            CopyButton(text: item.value)
                        }
                    }
                    GridRow(alignment: .firstTextBaseline) {
                        Picker("Custom base", selection: $customBase) {
                            ForEach(NumberBaseLogic.minBase...NumberBaseLogic.maxBase, id: \.self) { base in
                                Text("\(NumberBaseLogic.baseName(base)) (\(base))").tag(base)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 220)
                        Text(customValue)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                        CopyButton(text: customValue)
                    }
                }
            }
        }
    }
}
