import SwiftUI

/// 分段切换，例如「编码 / 解码」。
struct ModePicker<Value: Hashable>: View {
    private let title: String
    @Binding private var selection: Value
    private let options: [(value: Value, title: String)]

    init(_ title: String, selection: Binding<Value>, options: [(Value, String)]) {
        self.title = title
        _selection = selection
        self.options = options.map { (value: $0.0, title: $0.1) }
    }

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(options, id: \.value) { Text($0.title).tag($0.value) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

/// 单行输入框，自带粘贴与清空。
struct LineInput: View {
    let title: String
    @Binding var text: String
    let placeholder: String
    var isPrimary = true

    init(_ title: String, text: Binding<String>, placeholder: String, isPrimary: Bool = true) {
        self.title = title
        _text = text
        self.placeholder = placeholder
        self.isPrimary = isPrimary
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.small) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .fixedSize()
            TextField(title, text: $text, prompt: Text(placeholder).foregroundStyle(.tertiary))
                .textFieldStyle(.plain)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .accessibilityLabel(title)
            PasteButton(text: $text, isPrimary: isPrimary)
            Button { text = "" } label: { Label("清空", systemImage: "xmark.circle") }
                .buttonStyle(.panel)
                .disabled(text.isEmpty)
        }
        .padding(.leading, Theme.Spacing.regular)
        .padding(.trailing, Theme.Spacing.small)
        .frame(height: 42)
        .background(Theme.panelFill, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .strokeBorder(Theme.hairline)
        )
    }
}

/// 点一下就填入的示例。
struct ExampleChips: View {
    let examples: [String]
    let onPick: (String) -> Void

    var body: some View {
        FlowLayout(spacing: Theme.Spacing.tight, lineSpacing: Theme.Spacing.tight) {
            Text("示例").font(.system(size: 11)).foregroundStyle(.secondary)
            ForEach(examples, id: \.self) { example in
                Button { onPick(example) } label: {
                    Text(example)
                        .font(.system(size: 11, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.barFill, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 灰色说明文字。
struct HintText: View {
    private let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 尚无结果时的居中提示。
struct EmptyHint: View {
    let text: String
    let systemImage: String

    init(_ text: String, systemImage: String) {
        self.text = text
        self.systemImage = systemImage
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.small) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(Theme.Spacing.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ResultItem {
    let label: String
    let value: String
    var tint: Color?

    init(_ label: String, _ value: String, tint: Color? = nil) {
        self.label = label
        self.value = value
        self.tint = tint
    }
}

/// 若干「名称 — 值」组成的面板；无数据时显示空态或错误。
struct ResultPanel: View {
    let title: String
    let items: [ResultItem]
    var labelWidth: CGFloat = 130
    var emptyText = "输入内容后在这里显示结果"
    var emptyImage = "text.magnifyingglass"
    var error: String?

    var body: some View {
        Panel(title) {
            VStack(spacing: 0) {
                if let error {
                    ErrorBanner(message: error).padding(Theme.Spacing.small)
                }
                if items.isEmpty {
                    if error == nil {
                        EmptyHint(emptyText, systemImage: emptyImage).frame(minHeight: 120)
                    }
                } else {
                    ResultRows(items: items, labelWidth: labelWidth)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .top)
        } accessory: {
            CopyButton(text: items.map { "\($0.label)\t\($0.value)" }.joined(separator: "\n"), title: "复制全部")
        }
    }
}

/// 结果行列表，行间细分隔线。
struct ResultRows: View {
    let items: [ResultItem]
    var labelWidth: CGFloat = 130

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
            if index > 0 { Divider().padding(.leading, Theme.Spacing.regular) }
            ResultRow(label: item.label, value: item.value, labelWidth: labelWidth, tint: item.tint)
        }
    }
}

/// 数字输入 + 步进，直接键入时自动收进范围。
struct NumberField: View {
    private let title: String
    @Binding private var value: Int
    private let range: ClosedRange<Int>

    init(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) {
        self.title = title
        _value = value
        self.range = range
    }

    var body: some View {
        let clamped = Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) })
        OptionField(title) {
            TextField(title, value: clamped, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 52)
            Stepper(title, value: clamped, in: range)
        }
        .help("\(range.lowerBound)～\(range.upperBound)")
    }
}

struct TimeZonePicker: View {
    @Binding var selection: String

    var body: some View {
        Picker("时区", selection: $selection) {
            ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
        }
    }
}

/// 随机种子输入框的解析规则：留空表示每次随机。
enum SeedInput {
    struct InvalidSeed: LocalizedError {
        var errorDescription: String? { "随机种子必须是非负整数（0～\(UInt64.max)）" }
    }

    static func parse(_ text: String) throws -> UInt64? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let seed = UInt64(trimmed) else { throw InvalidSeed() }
        return seed
    }
}
