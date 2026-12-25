import SwiftUI
import AppKit

/// 剪贴板读写（工具里统一走这里）。
@MainActor
enum ClipboardHelper {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func paste() -> String {
        NSPasteboard.general.string(forType: .string) ?? ""
    }
}

/// 复制到剪贴板的按钮，复制后短暂显示 Copied。
struct CopyButton: View {
    let text: String
    var title: String = "Copy"
    @State private var copied = false

    var body: some View {
        Button {
            ClipboardHelper.copy(text)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                copied = false
            }
        } label: {
            Label(copied ? "Copied" : title, systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .disabled(text.isEmpty)
    }
}

/// 从剪贴板读取到绑定字符串。
struct PasteButton: View {
    @Binding var text: String
    var title: String = "Clipboard"

    var body: some View {
        Button {
            text = ClipboardHelper.paste()
        } label: {
            Label(title, systemImage: "doc.on.clipboard")
        }
    }
}

/// 等宽字体的多行输入框。
struct MonospaceTextEditor: View {
    let placeholder: String
    @Binding var text: String
    var minHeight: CGFloat = 160

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(minHeight: minHeight)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
    }
}

/// 只读等宽输出框，内容可选中复制。
struct OutputBox: View {
    let text: String
    var minHeight: CGFloat = 120
    var placeholder: String = ""

    var body: some View {
        ScrollView {
            Text(text.isEmpty ? placeholder : text)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(text.isEmpty ? .secondary : .primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .frame(minHeight: minHeight)
        .background(Color(nsColor: .textBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
    }
}

/// 橙色错误提示条。
struct ErrorBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .foregroundStyle(.orange)
            .textSelection(.enabled)
    }
}

/// 小标题。
struct ToolSectionTitle: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.headline)
    }
}
