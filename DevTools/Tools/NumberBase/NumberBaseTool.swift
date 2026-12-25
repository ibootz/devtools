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
    @State private var customBase = 32
    @State private var uppercase = false
    @State private var includePrefix = false
    @State private var groupSize = 0

    private func evaluate() -> (items: [ResultItem], error: String?) {
        guard !input.allSatisfy(\.isWhitespace) else { return ([], nil) }
        do {
            let common = try NumberBaseLogic.convertAll(
                input,
                fromBase: sourceBase,
                uppercase: uppercase,
                groupSize: groupSize,
                groupSeparator: " ",
                includePrefix: includePrefix
            )
            let custom = try NumberBaseLogic.convert(
                input,
                fromBase: sourceBase,
                toBase: customBase,
                uppercase: uppercase,
                groupSize: groupSize,
                groupSeparator: " ",
                includePrefix: includePrefix
            )
            return (common.map { ResultItem(Self.title($0.base), $0.value) } + [ResultItem(Self.title(customBase), custom)], nil)
        } catch {
            return ([], error.localizedDescription)
        }
    }

    var body: some View {
        let result = evaluate()
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            LineInput("数字", text: $input, placeholder: "255、0xff、1_000")
            OptionBar {
                basePicker("输入进制", selection: $sourceBase)
                basePicker("附加输出", selection: $customBase)
                OptionField("分组") {
                    Picker("分组", selection: $groupSize) {
                        Text("不分组").tag(0)
                        Text("每 3 位").tag(3)
                        Text("每 4 位").tag(4)
                    }
                }
                Toggle("大写", isOn: $uppercase)
                Toggle("前缀 0b/0o/0x", isOn: $includePrefix)
            }
            ResultPanel(
                title: "转换结果",
                items: result.items,
                labelWidth: 110,
                emptyText: "支持 2–36 进制、0b/0o/0x 前缀、下划线分隔与负号",
                emptyImage: "number",
                error: result.error
            )
        }
    }

    private func basePicker(_ title: String, selection: Binding<Int>) -> some View {
        OptionField(title) {
            Picker(title, selection: selection) {
                ForEach(NumberBaseLogic.minBase...NumberBaseLogic.maxBase, id: \.self) { Text(Self.title($0)).tag($0) }
            }
        }
    }

    private static func title(_ base: Int) -> String {
        switch base {
        case 2: return "二进制 (2)"
        case 8: return "八进制 (8)"
        case 10: return "十进制 (10)"
        case 16: return "十六进制 (16)"
        default: return "\(base) 进制"
        }
    }
}
