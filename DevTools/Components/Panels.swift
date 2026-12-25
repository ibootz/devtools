import SwiftUI

/// 带标题栏的卡片，所有输入、输出与结果区的统一外框。
struct Panel<Content: View, Accessory: View>: View {
    private let title: String
    private let caption: String?
    private let content: Content
    private let accessory: Accessory

    init(
        _ title: String,
        caption: String? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.title = title
        self.caption = caption
        self.content = content()
        self.accessory = accessory()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Spacing.tight) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .layoutPriority(1)
                if let caption {
                    Text(caption)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: Theme.Spacing.small)
                accessory
            }
            .padding(.leading, Theme.Spacing.regular)
            .padding(.trailing, Theme.Spacing.small)
            .frame(height: 34)
            .background(Theme.headerFill)
            Divider()
            content
        }
        .background(Theme.panelFill)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .strokeBorder(Theme.hairline)
        )
    }
}

/// 可编辑的代码面板，自带粘贴与清空。
struct CodeInput: View {
    private let title: String
    @Binding private var text: String
    private let placeholder: String
    private let minHeight: CGFloat
    private let highlights: [TextHighlight]
    private let isPrimary: Bool

    /// - Parameter isPrimary: 是否响应 ⇧⌘V；一个工具里只留一个主输入。
    init(
        _ title: String = "输入",
        text: Binding<String>,
        placeholder: String,
        minHeight: CGFloat = Theme.panelMinHeight,
        highlights: [TextHighlight] = [],
        isPrimary: Bool = true
    ) {
        self.isPrimary = isPrimary
        self.title = title
        _text = text
        self.placeholder = placeholder
        self.minHeight = minHeight
        self.highlights = highlights
    }

    var body: some View {
        Panel(title, caption: TextMetrics.summary(of: text)) {
            CodeTextView(text: $text, placeholder: placeholder, highlights: highlights)
                .frame(minHeight: minHeight)
                .accessibilityLabel(title)
        } accessory: {
            PasteButton(text: $text, isPrimary: isPrimary)
            Button { text = "" } label: { Label("清空", systemImage: "xmark.circle") }
                .buttonStyle(.panel)
                .disabled(text.isEmpty)
                .help("清空")
        }
    }
}

/// 只读的代码面板，自带复制；主输出响应 ⇧⌘C；有错误时在面板内显示错误条，布局不跳动。
struct CodeOutput: View {
    private let title: String
    private let text: String
    private let placeholder: String
    private let error: String?
    private let status: String?
    private let isUpdating: Bool
    private let minHeight: CGFloat
    private let highlights: [TextHighlight]
    private let isPrimary: Bool

    init(
        _ title: String = "输出",
        text: String,
        placeholder: String = "",
        error: String? = nil,
        status: String? = nil,
        isUpdating: Bool = false,
        minHeight: CGFloat = Theme.panelMinHeight,
        highlights: [TextHighlight] = [],
        isPrimary: Bool = true
    ) {
        self.status = status
        self.isPrimary = isPrimary
        self.title = title
        self.text = text
        self.placeholder = placeholder
        self.error = error
        self.isUpdating = isUpdating
        self.minHeight = minHeight
        self.highlights = highlights
    }

    var body: some View {
        Panel(title, caption: TextMetrics.summary(of: text)) {
            VStack(spacing: 0) {
                if let error {
                    ErrorBanner(message: error)
                        .padding(Theme.Spacing.small)
                }
                CodeTextView(
                    text: .constant(text),
                    placeholder: error == nil ? placeholder : "",
                    isEditable: false,
                    highlights: highlights
                )
                .accessibilityLabel(title)
            }
            .frame(minHeight: minHeight)
        } accessory: {
            if isUpdating {
                ProgressView().controlSize(.mini)
            }
            if let status { StatusBadge(text: status, systemImage: "checkmark", color: .green) }
            CopyButton(text: text, isPrimary: isPrimary)
        }
    }
}

/// 两个或多个面板：宽度足够时并排，否则上下堆叠，并填满剩余高度。
struct ToolSplit<Content: View>: View {
    @Environment(\.toolContentWidth) private var width
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        // AnyLayout 切换方向时保留子视图身份，窗口缩放不会丢失输入与光标。
        let layout = width >= Theme.sideBySideWidth
            ? AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.regular))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.regular))
        layout { content }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 选项条：控件自动折行。
struct OptionBar<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        if Content.self != EmptyView.self {
            FlowLayout(spacing: 16, lineSpacing: Theme.Spacing.small) { content }
                .toggleStyle(.checkbox)
                .padding(.horizontal, Theme.Spacing.regular)
                .padding(.vertical, Theme.Spacing.small)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.barFill, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }
}

/// 选项条里「标签 + 控件」的一组。
struct OptionField<Content: View>: View {
    private let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.tight) {
            Text(title).foregroundStyle(.secondary)
            content.labelsHidden()
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// 一行「名称 — 值」，悬停高亮，行尾可复制。放在 `Panel` 里使用。
struct ResultRow: View {
    let label: String
    let value: String
    var labelWidth: CGFloat = 130
    var tint: Color?

    /// 超长值只显示开头，复制仍为全文。
    private static let displayLimit = 2_000
    private var displayValue: String {
        value.utf8.count > Self.displayLimit ? value.prefix(Self.displayLimit) + "…" : value
    }

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.regular) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: labelWidth, alignment: .leading)
            Text(value.isEmpty ? "—" : displayValue)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(value.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(tint ?? .primary))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            CopyButton(text: value, isCompact: true)
                .opacity(isHovering ? 1 : 0.4)
        }
        .padding(.leading, Theme.Spacing.regular)
        .padding(.trailing, Theme.Spacing.small)
        .padding(.vertical, 5)
        .background(isHovering ? Theme.barFill : .clear)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }
}

/// 状态标签，例如「签名有效」「已过期」。
struct StatusBadge: View {
    let text: String
    var systemImage: String?
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.13), in: Capsule())
    }
}

/// 从左到右排列、放不下就换行的布局。
struct FlowLayout: Layout {
    var spacing: CGFloat = 12
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, frame) in arrange(subviews, width: bounds.width).frames.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var row: [Int] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0

        func finishRow() {
            for index in row { frames[index].origin.y = y + (rowHeight - frames[index].height) / 2 }
            row.removeAll()
        }

        for (index, subview) in subviews.enumerated() {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width {
                size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if x > 0, x + size.width > width {
                finishRow()
                y += rowHeight + lineSpacing
                x = 0
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            row.append(index)
            maxX = max(maxX, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        finishRow()
        return (frames, CGSize(width: maxX, height: y + rowHeight))
    }
}
