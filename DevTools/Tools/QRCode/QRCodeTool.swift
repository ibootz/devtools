import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum QRCodeTool {
    static let tool = Tool(
        id: "qrcode",
        name: "二维码读取/生成",
        subtitle: "读取图片中的二维码，或将文本生成二维码",
        icon: "qrcode",
        category: .generator,
        keywords: ["QR", "QRCode", "二维码"]
    ) {
        QRCodeView()
    }
}

struct QRCodeView: View {
    @State private var text = ""
    @State private var correctionLevel: QRCodeCorrectionLevel = .medium
    @State private var pixelSize: Int = 512
    @State private var foregroundColor: Color = .black
    @State private var backgroundColor: Color = .white

    @State private var qrImage: NSImage?
    @State private var generateError: String?

    @State private var decodedMessages: [String] = []
    @State private var readError: String?

    private let sizeOptions = [128, 256, 512, 1024]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            generateSection
            Divider()
            readSection
        }
        .onChange(of: text) { _, _ in regenerate() }
        .onChange(of: correctionLevel) { _, _ in regenerate() }
        .onChange(of: pixelSize) { _, _ in regenerate() }
        .onChange(of: foregroundColor) { _, _ in regenerate() }
        .onChange(of: backgroundColor) { _, _ in regenerate() }
    }

    // MARK: - 生成区

    private var generateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolSectionTitle("生成二维码")

            MonospaceTextEditor(placeholder: "输入要生成二维码的文本或 URL", text: $text, minHeight: 90)

            HStack(spacing: 8) {
                PasteButton(text: $text)
                CopyButton(text: text)
                Button("Clear") { text = "" }
                Spacer()
            }

            HStack(spacing: 16) {
                Picker("纠错级别", selection: $correctionLevel) {
                    ForEach(QRCodeCorrectionLevel.allCases) { level in
                        Text("纠错 \(level.title)").tag(level)
                    }
                }
                .frame(maxWidth: 220)

                Picker("尺寸", selection: $pixelSize) {
                    ForEach(sizeOptions, id: \.self) { size in
                        Text("\(size) × \(size)").tag(size)
                    }
                }
                .frame(maxWidth: 220)
            }

            HStack(spacing: 16) {
                ColorPicker("前景色", selection: $foregroundColor, supportsOpacity: false)
                ColorPicker("背景色", selection: $backgroundColor, supportsOpacity: false)
            }

            if let generateError {
                ErrorBanner(message: generateError)
            }

            if let qrImage {
                VStack(alignment: .leading, spacing: 8) {
                    Image(nsImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 280, minHeight: 240)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))

                    HStack(spacing: 8) {
                        Button("Copy Image") { copyGeneratedImage() }
                        Text("\(Int(qrImage.size.width)) × \(Int(qrImage.size.height)) px")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if generateError == nil {
                Text("输入文本后自动生成二维码")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 读取区

    private var readSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolSectionTitle("读取二维码")

            HStack(spacing: 8) {
                Button {
                    readFromClipboard()
                } label: {
                    Label("从剪贴板图片读取", systemImage: "doc.on.clipboard")
                }

                Button {
                    readFromFile()
                } label: {
                    Label("选择图片文件...", systemImage: "folder")
                }

                Spacer()

                if !decodedMessages.isEmpty {
                    Button("Clear") {
                        decodedMessages = []
                        readError = nil
                    }
                }
            }

            if let readError {
                ErrorBanner(message: readError)
            }

            if decodedMessages.isEmpty {
                if readError == nil {
                    Text("支持 PNG、JPEG、TIFF 等常见图片格式")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(Array(decodedMessages.enumerated()), id: \.offset) { index, message in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(decodedMessages.count > 1 ? "结果 \(index + 1)" : "结果")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            CopyButton(text: message)
                        }
                        OutputBox(text: message, minHeight: 48)
                    }
                }
            }
        }
    }

    // MARK: - 动作

    private func regenerate() {
        generateError = nil
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            qrImage = nil
            return
        }
        let options = QRCodeOptions(
            correctionLevel: correctionLevel,
            size: CGFloat(pixelSize),
            foregroundColor: nsColor(from: foregroundColor, fallback: .black),
            backgroundColor: nsColor(from: backgroundColor, fallback: .white)
        )
        do {
            qrImage = try QRCodeLogic.generate(text, options: options)
        } catch {
            qrImage = nil
            generateError = error.localizedDescription
        }
    }

    private func nsColor(from color: Color, fallback: NSColor) -> NSColor {
        NSColor(color).usingColorSpace(.deviceRGB) ?? fallback
    }

    private func copyGeneratedImage() {
        guard let qrImage else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([qrImage])
    }

    private func readFromClipboard() {
        readError = nil
        decodedMessages = []
        let pasteboard = NSPasteboard.general
        guard let image = NSImage(pasteboard: pasteboard) else {
            readError = "剪贴板中没有图片"
            return
        }
        decode(image)
    }

    private func readFromFile() {
        readError = nil
        decodedMessages = []
        let panel = NSOpenPanel()
        panel.title = "选择包含二维码的图片"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let image = NSImage(contentsOf: url) else {
            readError = "无法读取所选图片文件"
            return
        }
        decode(image)
    }

    private func decode(_ image: NSImage) {
        let messages = QRCodeLogic.read(from: image)
        if messages.isEmpty {
            readError = "未从图片中识别到二维码"
        } else {
            decodedMessages = messages
        }
    }
}
