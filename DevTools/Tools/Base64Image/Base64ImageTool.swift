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
    @State private var isDecoding = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            ModePicker("方向", selection: $isDecoding, options: [(false, "图片 → Base64"), (true, "Base64 → 图片")])
            // 两页都保留，切换时不丢内容。
            ZStack(alignment: .top) {
                Base64ImageEncoder().opacity(isDecoding ? 0 : 1).disabled(isDecoding).accessibilityHidden(isDecoding)
                Base64ImageDecoder().opacity(isDecoding ? 1 : 0).disabled(!isDecoding).accessibilityHidden(!isDecoding)
            }
        }
    }
}

private struct Base64ImageEncoder: View {
    private struct Settings: Equatable {
        var format = Base64ImageFormat.png
        var quality = 0.9
    }

    @State private var image: NSImage?
    @State private var name = ""
    @State private var settings = Settings()
    @State private var asDataURL = true
    @State private var payload: Base64ImagePayload?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            OptionBar {
                ModePicker("输出", selection: $asDataURL, options: [(true, "Data URL"), (false, "纯 Base64")])
                OptionField("图片格式") {
                    Picker("图片格式", selection: $settings.format) {
                        ForEach(Base64ImageFormat.allCases) { Text($0.title).tag($0) }
                    }
                }
                if settings.format == .jpeg {
                    OptionField("质量") {
                        Slider(value: $settings.quality, in: 0.1...1).frame(width: 130)
                    }
                    Text(settings.quality.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                }
            }
            ToolSplit {
                ImageSource(title: "图片", image: image, caption: caption) { image, name in
                    self.image = image
                    self.name = name
                    encode()
                } onError: { errorMessage = $0 }
                CodeOutput(
                    asDataURL ? "Data URL" : "Base64",
                    text: payload.map { asDataURL ? $0.dataURL : $0.base64 } ?? "",
                    placeholder: "选择图片后显示编码结果",
                    error: errorMessage
                )
            }
        }
        .onChange(of: settings) { encode() }
    }

    private var caption: String? {
        guard let image else { return nil }
        let size = "\(Int(image.size.width)) × \(Int(image.size.height))"
        let bytes = payload.map { " · " + Int64($0.byteCount).formatted(.byteCount(style: .file)) } ?? ""
        return "\(name) · \(size)\(bytes)"
    }

    private func encode() {
        guard let image else { return }
        do {
            payload = try Base64ImageLogic.encode(
                image: image,
                format: settings.format,
                jpegQuality: CGFloat(settings.quality)
            )
            errorMessage = nil
        } catch {
            payload = nil
            errorMessage = error.localizedDescription
        }
    }
}

private struct Base64ImageDecoder: View {
    private struct Outcome {
        var result: Base64ImageDecodeResult?
        var image: NSImage?
        var error: String?
    }

    @State private var input = ""
    @State private var outcome = Outcome()

    var body: some View {
        ToolSplit {
            CodeInput("Base64 或 Data URL", text: $input, placeholder: "data:image/png;base64,...")
            Panel("图片", caption: caption) {
                VStack(spacing: 0) {
                    if let error = outcome.error {
                        ErrorBanner(message: error).padding(Theme.Spacing.small)
                    }
                    if let image = outcome.image {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(Theme.Spacing.regular)
                    } else {
                        EmptyHint("粘贴 Base64 后显示图片", systemImage: "photo")
                    }
                }
                .frame(minHeight: Theme.panelMinHeight, idealHeight: Theme.panelMinHeight)
            } accessory: {
                CopyButton(text: outcome.result?.dataURL ?? "", title: "复制 Data URL")
            }
        }
        .onChange(of: input) { outcome = Self.decode(input) }
    }

    private var caption: String? {
        outcome.result.map { result in
            let size = Int64(result.byteCount).formatted(.byteCount(style: .file))
            let mime = result.declaredMimeType.map { " · 声明 \($0)" } ?? ""
            return "\(result.format.displayName) · \(size)\(mime)"
        }
    }

    private static func decode(_ input: String) -> Outcome {
        guard !input.allSatisfy(\.isWhitespace) else { return Outcome() }
        do {
            let decoded = try Base64ImageLogic.decodeToImage(input.trimmingCharacters(in: .whitespacesAndNewlines))
            switch decoded.image {
            case .success(let image): return Outcome(result: decoded.result, image: image)
            case .failure(let error): return Outcome(result: decoded.result, error: error.localizedDescription)
            }
        } catch {
            return Outcome(error: error.localizedDescription)
        }
    }
}
