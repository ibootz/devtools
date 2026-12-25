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
    @State private var isReading = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            ModePicker("操作", selection: $isReading, options: [(false, "生成"), (true, "识别")])
            // 两页都保留，切换时不丢内容。
            ZStack(alignment: .top) {
                QRCodeGenerator().opacity(isReading ? 0 : 1).disabled(isReading).accessibilityHidden(isReading)
                QRCodeReader().opacity(isReading ? 1 : 0).disabled(!isReading).accessibilityHidden(!isReading)
            }
        }
    }
}

private struct QRCodeGenerator: View {
    private struct Request: Equatable {
        var text = ""
        var level = QRCodeCorrectionLevel.medium
        var pixels = 512
        var foreground = Color.black
        var background = Color.white
    }

    @State private var request = Request()
    @State private var image: NSImage?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            OptionBar {
                OptionField("纠错级别") {
                    Picker("纠错级别", selection: $request.level) {
                        ForEach(QRCodeCorrectionLevel.allCases) { Text($0.title).tag($0) }
                    }
                }
                OptionField("尺寸") {
                    Picker("尺寸", selection: $request.pixels) {
                        ForEach([128, 256, 512, 1024], id: \.self) { Text("\($0) × \($0)").tag($0) }
                    }
                }
                OptionField("前景色") { ColorPicker("前景色", selection: $request.foreground, supportsOpacity: false) }
                OptionField("背景色") { ColorPicker("背景色", selection: $request.background, supportsOpacity: false) }
            }
            if let errorMessage { ErrorBanner(message: errorMessage) }
            ToolSplit {
                CodeInput("内容", text: $request.text, placeholder: "输入文本或 URL")
                Panel("二维码", caption: image.map { "\(Int($0.size.width)) × \(Int($0.size.height)) px" }) {
                    Group {
                        if let image {
                            Image(nsImage: image)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: 360, maxHeight: 360)
                                .padding(Theme.Spacing.page)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .draggable(Image(nsImage: image))
                        } else {
                            EmptyHint("输入内容后自动生成", systemImage: "qrcode")
                        }
                    }
                    .frame(minHeight: Theme.panelMinHeight, idealHeight: 320)
                } accessory: {
                    Button(action: copyImage) { Label("复制图片", systemImage: "doc.on.doc") }
                        .buttonStyle(.panel)
                        .disabled(image == nil)
                    Button(action: saveImage) { Label("存储为 PNG", systemImage: "square.and.arrow.down") }
                        .buttonStyle(.panel)
                        .disabled(image == nil)
                }
            }
        }
        .onChange(of: request) { regenerate() }
    }

    private func regenerate() {
        errorMessage = nil
        guard !request.text.allSatisfy(\.isWhitespace) else {
            image = nil
            return
        }
        do {
            image = try QRCodeLogic.generate(request.text, options: QRCodeOptions(
                correctionLevel: request.level,
                size: CGFloat(request.pixels),
                foregroundColor: NSColor(request.foreground).usingColorSpace(.deviceRGB) ?? .black,
                backgroundColor: NSColor(request.background).usingColorSpace(.deviceRGB) ?? .white
            ))
        } catch {
            image = nil
            errorMessage = error.localizedDescription
        }
    }

    private func copyImage() {
        guard let image else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    private func saveImage() {
        guard let data = image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?
            .representation(using: .png, properties: [:]) else {
            errorMessage = "无法生成 PNG 数据"
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "二维码.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url)
        } catch {
            errorMessage = "存储失败：\(error.localizedDescription)"
        }
    }
}

private struct QRCodeReader: View {
    @State private var image: NSImage?
    @State private var caption: String?
    @State private var messages: [String] = []
    @State private var errorMessage: String?

    var body: some View {
        ToolSplit {
            ImageSource(title: "图片", image: image, caption: caption) { image, name in
                self.image = image
                caption = name
                messages = QRCodeLogic.read(from: image)
                errorMessage = messages.isEmpty ? "未从图片中识别到二维码" : nil
            } onError: { errorMessage = $0 }
            CodeOutput(
                messages.count > 1 ? "识别结果（\(messages.count) 个）" : "识别结果",
                text: messages.joined(separator: "\n"),
                placeholder: "识别到的内容会显示在这里",
                error: errorMessage
            )
        }
    }
}
