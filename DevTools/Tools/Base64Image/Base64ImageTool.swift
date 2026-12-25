import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum Base64ImageTool {
    static let tool = Tool(
        id: "base64image",
        name: "Base64 图片编解码",
        subtitle: "将图片编码为 Base64 或从 Base64 解码图片",
        icon: "photo",
        category: .encoder,
        keywords: ["Base64", "Image", "图片"]
    ) {
        Base64ImageView()
    }
}

struct Base64ImageView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case encode
        case decode

        var id: String { rawValue }
        var title: String { self == .encode ? "图片 → Base64" : "Base64 → 图片" }
    }

    private enum OutputStyle: String, CaseIterable, Identifiable {
        case base64
        case dataURL

        var id: String { rawValue }
        var title: String { self == .base64 ? "Base64" : "Data URL" }
    }

    @State private var mode: Mode = .encode

    // 编码状态
    @State private var sourceImage: NSImage?
    @State private var sourceName: String = ""
    @State private var format: Base64ImageFormat = .png
    @State private var jpegQuality: Double = 0.9
    @State private var outputStyle: OutputStyle = .base64
    @State private var encodedPayload: Base64ImagePayload?
    @State private var encodeError: String?

    // 解码状态
    @State private var base64Input: String = ""
    @State private var decodedResult: Base64ImageDecodeResult?
    @State private var decodedImage: NSImage?
    @State private var decodeError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("模式", selection: $mode) {
                ForEach(Mode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 360)

            if mode == .encode {
                encodeSection
            } else {
                decodeSection
            }
        }
    }

    // MARK: - 图片 → Base64

    private var encodeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ToolSectionTitle("Source Image")
                Spacer()
                Button {
                    pasteImageFromClipboard()
                } label: {
                    Label("Paste Image", systemImage: "doc.on.clipboard")
                }
                Button {
                    chooseImageFile()
                } label: {
                    Label("Choose File...", systemImage: "folder")
                }
            }

            if let image = sourceImage {
                HStack(alignment: .top, spacing: 12) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 240, maxHeight: 160)
                        .background(Color(nsColor: .textBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sourceName.isEmpty ? "图片" : sourceName)
                            .font(.callout)
                            .lineLimit(1)
                        Text("\(Int(image.size.width)) × \(Int(image.size.height)) px")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            } else {
                Text("粘贴剪贴板图片或选择文件以生成 Base64")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }

            HStack(spacing: 12) {
                Picker("格式", selection: $format) {
                    ForEach(Base64ImageFormat.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .frame(maxWidth: 180)

                if format == .jpeg {
                    Text("质量")
                        .font(.callout)
                    Slider(value: $jpegQuality, in: 0.1...1.0)
                        .frame(maxWidth: 150)
                    Text("\(Int(jpegQuality * 100))%")
                        .font(.caption)
                        .monospacedDigit()
                        .frame(width: 40, alignment: .leading)
                }

                Spacer()

                Button("Encode") { encodeImage() }
                    .disabled(sourceImage == nil)
            }

            if let error = encodeError {
                ErrorBanner(message: error)
            }

            if let payload = encodedPayload {
                HStack {
                    Picker("输出", selection: $outputStyle) {
                        ForEach(OutputStyle.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .frame(maxWidth: 200)

                    Text("\(payload.format.displayName) · \(payload.byteCount) bytes")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    CopyButton(text: encodeOutputText(payload))
                }
                OutputBox(text: encodeOutputText(payload), minHeight: 150)
            }
        }
        .onChange(of: format) { _, _ in
            if sourceImage != nil { encodeImage() }
        }
        .onChange(of: jpegQuality) { _, _ in
            if sourceImage != nil && format == .jpeg { encodeImage() }
        }
    }

    private func encodeOutputText(_ payload: Base64ImagePayload) -> String {
        outputStyle == .base64 ? payload.base64 : payload.dataURL
    }

    private func encodeImage() {
        guard let image = sourceImage else { return }
        do {
            encodedPayload = try Base64ImageLogic.encode(
                image: image,
                format: format,
                jpegQuality: CGFloat(jpegQuality)
            )
            encodeError = nil
        } catch {
            encodedPayload = nil
            encodeError = error.localizedDescription
        }
    }

    private func pasteImageFromClipboard() {
        guard let image = NSImage(pasteboard: .general) else {
            encodeError = "剪贴板中没有图片"
            return
        }
        sourceImage = image
        sourceName = "剪贴板图片"
        encodeError = nil
        encodeImage()
    }

    private func chooseImageFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .gif, .bmp, .webP]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "选择图片"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let image = NSImage(contentsOf: url) else {
            sourceImage = nil
            sourceName = ""
            encodedPayload = nil
            encodeError = "无法读取图片：\(url.lastPathComponent)"
            return
        }
        sourceImage = image
        sourceName = url.lastPathComponent
        encodeError = nil
        encodeImage()
    }

    // MARK: - Base64 → 图片

    private var decodeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ToolSectionTitle("Base64 or Data URL")
                Spacer()
                PasteButton(text: $base64Input, title: "Paste Base64")
                Button("Clear") { base64Input = "" }
            }

            MonospaceTextEditor(
                placeholder: "粘贴 Base64 或 data:image/png;base64,...",
                text: $base64Input,
                minHeight: 140
            )
            .onChange(of: base64Input) { _, newValue in
                decodeInput(newValue)
            }

            if let error = decodeError {
                ErrorBanner(message: error)
            }

            if let result = decodedResult {
                HStack(spacing: 12) {
                    Text("类型：\(result.format.displayName)")
                    Text("大小：\(result.byteCount) bytes")
                    if let mime = result.declaredMimeType {
                        Text("声明 MIME：\(mime)")
                    }
                    Spacer()
                    CopyButton(text: result.dataURL, title: "Copy Data URL")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if let image = decodedImage {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 320, maxHeight: 220)
                        .background(Color(nsColor: .textBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
                }
            }
        }
    }

    private func decodeInput(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            decodedResult = nil
            decodedImage = nil
            decodeError = nil
            return
        }
        do {
            let result = try Base64ImageLogic.decodeBase64(trimmed)
            decodedResult = result
            if let image = NSImage(data: result.data), image.size.width > 0, image.size.height > 0 {
                decodedImage = image
                decodeError = nil
            } else {
                decodedImage = nil
                decodeError = Base64ImageError.invalidImageData.localizedDescription
            }
        } catch {
            decodedResult = nil
            decodedImage = nil
            decodeError = error.localizedDescription
        }
    }
}
