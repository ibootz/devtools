import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// 图片输入区：粘贴、选文件或拖入；已有图片时显示缩略图。
struct ImageSource: View {
    let title: String
    let image: NSImage?
    var caption: String?
    /// 第二个参数是来源名称。
    let onImage: (NSImage, String) -> Void
    let onError: (String) -> Void

    @State private var isTargeted = false

    var body: some View {
        Panel(title, caption: caption) {
            Group {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(Theme.Spacing.regular)
                } else {
                    EmptyHint("拖入图片，或用右上角按钮粘贴、选择文件", systemImage: "photo.badge.plus")
                }
            }
            .frame(minHeight: Theme.panelMinHeight, idealHeight: Theme.panelMinHeight)
            .background(isTargeted ? Color.accentColor.opacity(0.1) : .clear)
            .contentShape(Rectangle())
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                load(url)
                return true
            } isTargeted: { isTargeted = $0 }
        } accessory: {
            Button(action: paste) { Label("粘贴图片", systemImage: "doc.on.clipboard") }
                .buttonStyle(.panel)
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .help("粘贴剪贴板里的图片（⇧⌘V）")
            Button(action: choose) { Label("选择文件", systemImage: "folder") }
                .buttonStyle(.panel)
        }
    }

    private func paste() {
        guard let image = NSImage(pasteboard: .general) else {
            onError("剪贴板中没有图片")
            return
        }
        onImage(image, "剪贴板图片")
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.title = "选择图片"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load(url)
    }

    private func load(_ url: URL) {
        guard let image = NSImage(contentsOf: url) else {
            onError("无法读取图片：\(url.lastPathComponent)")
            return
        }
        onImage(image, url.lastPathComponent)
    }
}
