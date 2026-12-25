import SwiftUI
import AppKit

/// 剪贴板读写（工具里统一走这里）。
@MainActor
enum ClipboardHelper {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// 剪贴板里没有文本时返回 nil。
    static func paste() -> String? {
        NSPasteboard.general.string(forType: .string)
    }
}

/// 面板标题栏里的小按钮：平时无底色，悬停时浮现。
struct PanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .labelStyle(.titleAndIcon)
                .font(.system(size: 11.5))
                .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    Color.primary.opacity(!isEnabled ? 0 : configuration.isPressed ? 0.14 : isHovering ? 0.08 : 0),
                    in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                )
                .contentShape(Rectangle())
                .onHover { isHovering = $0 }
        }
    }
}

extension ButtonStyle where Self == PanelButtonStyle {
    static var panel: PanelButtonStyle { PanelButtonStyle() }
}

/// 复制到剪贴板的按钮，复制后短暂显示「已复制」。
struct CopyButton: View {
    let text: String
    var title: String = "复制"
    /// 主输出的复制按钮响应 ⇧⌘C。
    var isPrimary = false
    /// 只显示图标，用于结果行。
    var isCompact = false
    @State private var copyCount = 0
    @State private var copied = false

    var body: some View {
        Button {
            ClipboardHelper.copy(text)
            copied = true
            copyCount += 1
        } label: {
            let symbol = copied ? "checkmark" : "doc.on.doc"
            if isCompact {
                Image(systemName: symbol).accessibilityLabel(title)
            } else {
                Label(copied ? "已复制" : title, systemImage: symbol)
            }
        }
        .buttonStyle(.panel)
        .disabled(text.isEmpty)
        .keyboardShortcut(isPrimary ? KeyboardShortcut("c", modifiers: [.command, .shift]) : nil)
        .help(isPrimary ? "\(title)（⇧⌘C）" : title)
        .task(id: copyCount) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { copied = false }
        }
    }
}

/// 从剪贴板读取到绑定字符串；剪贴板里没有文本时保留原内容。
struct PasteButton: View {
    @Binding var text: String
    var title: String = "粘贴"
    /// 主输入的粘贴按钮响应 ⇧⌘V。
    var isPrimary = false

    var body: some View {
        Button {
            if let content = ClipboardHelper.paste() { text = content }
        } label: {
            Label(title, systemImage: "doc.on.clipboard")
        }
        .buttonStyle(.panel)
        .keyboardShortcut(isPrimary ? KeyboardShortcut("v", modifiers: [.command, .shift]) : nil)
        .help(isPrimary ? "用剪贴板内容替换（⇧⌘V）" : "用剪贴板内容替换")
    }
}

/// 橙色错误提示条。
struct ErrorBanner: View {
    let message: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.tight) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(message)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12))
        .foregroundStyle(.orange)
        .padding(.horizontal, Theme.Spacing.regular)
        .padding(.vertical, Theme.Spacing.small)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
    }
}
