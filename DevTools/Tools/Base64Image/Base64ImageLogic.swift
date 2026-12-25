import Foundation
import AppKit

/// 图片编码为 Base64 时支持的目标格式。
enum Base64ImageFormat: String, CaseIterable, Identifiable {
    case png
    case jpeg

    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        }
    }

    var mimeType: String {
        switch self {
        case .png: return "image/png"
        case .jpeg: return "image/jpeg"
        }
    }

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        }
    }
}

/// 通过魔数识别出的图片类型。
enum Base64ImageFileType: String, Equatable {
    case png
    case jpeg
    case gif
    case webp
    case bmp
    case unknown

    var displayName: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        case .gif: return "GIF"
        case .webp: return "WebP"
        case .bmp: return "BMP"
        case .unknown: return "Unknown"
        }
    }

    var mimeType: String? {
        switch self {
        case .png: return "image/png"
        case .jpeg: return "image/jpeg"
        case .gif: return "image/gif"
        case .webp: return "image/webp"
        case .bmp: return "image/bmp"
        case .unknown: return nil
        }
    }
}

/// 编码结果。
struct Base64ImagePayload: Equatable {
    /// 纯 Base64 字符串（标准字母表、带填充）。
    var base64: String
    /// data URL：`data:<mime>;base64,<base64>`。
    var dataURL: String
    /// 编码后的字节数。
    var byteCount: Int
    /// 图片类型。
    var format: Base64ImageFileType
}

/// 解码结果（不含 NSImage）。
struct Base64ImageDecodeResult: Equatable {
    /// 解码后的原始字节。
    var data: Data
    /// 通过魔数识别出的类型；无法识别时为 `.unknown`。
    var format: Base64ImageFileType
    /// 输入 data URL 中声明的 MIME 类型（若有）。
    var declaredMimeType: String?
    /// 规范化后的 Base64 字符串（标准字母表、带填充）。
    var base64: String
    /// 规范化后的 data URL。
    var dataURL: String
    /// 字节数。
    var byteCount: Int
}

/// 解码结果与由它建出的图片。
struct Base64ImageDecodedImage {
    var result: Base64ImageDecodeResult
    var image: Result<NSImage, Base64ImageError>
}

enum Base64ImageError: LocalizedError, Equatable {
    case emptyInput
    case invalidBase64
    case invalidImageData
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "输入为空，请粘贴 Base64 图片数据或 data URL"
        case .invalidBase64:
            return "输入不是合法的 Base64 或 data URL"
        case .invalidImageData:
            return "解码得到的字节不是可识别的图片"
        case .encodingFailed:
            return "无法将图片编码为目标格式"
        }
    }
}

/// 图片与 Base64 / data URL 互转。纯逻辑函数无 MainActor 约束；涉及 NSImage 的函数标 @MainActor。
enum Base64ImageLogic {

    // MARK: - 纯逻辑

    /// 通过文件头魔数识别图片类型（PNG / JPEG / GIF / WebP / BMP）。
    static func detectImageType(data: Data) -> Base64ImageFileType {
        let bytes = [UInt8](data.prefix(16))

        // PNG: 89 50 4E 47 0D 0A 1A 0A
        if bytes.count >= 8, bytes[0...7] == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] {
            return .png
        }
        // JPEG: FF D8 FF
        if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF {
            return .jpeg
        }
        // GIF: "GIF87a" / "GIF89a"
        if bytes.count >= 6 {
            let magic = String(bytes: bytes[0...5], encoding: .ascii)
            if magic == "GIF87a" || magic == "GIF89a" {
                return .gif
            }
        }
        // WebP: "RIFF" ???? "WEBP"
        if bytes.count >= 12 {
            let riff = String(bytes: bytes[0...3], encoding: .ascii)
            let webp = String(bytes: bytes[8...11], encoding: .ascii)
            if riff == "RIFF" && webp == "WEBP" {
                return .webp
            }
        }
        // BMP: "BM"
        if bytes.count >= 2, bytes[0] == 0x42, bytes[1] == 0x4D {
            return .bmp
        }
        return .unknown
    }

    /// 拼接 data URL。
    static func dataURL(base64: String, mimeType: String) -> String {
        "data:\(mimeType);base64,\(base64)"
    }

    /// 原始图片字节 → Base64 载荷（自动按魔数识别类型；无法识别时 mime 回退为 application/octet-stream）。
    static func encodeData(_ data: Data, mimeType: String? = nil) -> Base64ImagePayload {
        let base64 = data.base64EncodedString()
        let format = detectImageType(data: data)
        let resolvedMime = mimeType ?? format.mimeType ?? "application/octet-stream"
        return Base64ImagePayload(
            base64: base64,
            dataURL: dataURL(base64: base64, mimeType: resolvedMime),
            byteCount: data.count,
            format: format
        )
    }

    /// 解析 Base64 或 data URL（容错空白、URL-safe 字母表与缺失填充）。
    static func decodeBase64(_ input: String) throws -> Base64ImageDecodeResult {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Base64ImageError.emptyInput }

        var payload = trimmed
        var declaredMime: String?

        if trimmed.prefix(5).lowercased() == "data:" {
            guard let comma = trimmed.firstIndex(of: ",") else {
                throw Base64ImageError.invalidBase64
            }
            let headerStart = trimmed.index(trimmed.startIndex, offsetBy: 5)
            let header = String(trimmed[headerStart..<comma])
            let parts = header.split(separator: ";").map {
                String($0).trimmingCharacters(in: .whitespaces)
            }
            guard parts.contains(where: { $0.lowercased() == "base64" }) else {
                throw Base64ImageError.invalidBase64
            }
            if let first = parts.first, !first.isEmpty, first.lowercased().hasPrefix("image/") {
                declaredMime = first.lowercased()
            }
            payload = String(trimmed[trimmed.index(after: comma)...])
        }

        guard let data = try? Base64Decoding.decode(payload) else {
            throw Base64ImageError.invalidBase64
        }
        guard !data.isEmpty else { throw Base64ImageError.emptyInput }

        let type = detectImageType(data: data)
        let canonicalBase64 = data.base64EncodedString()
        let mime = declaredMime ?? type.mimeType ?? "application/octet-stream"
        return Base64ImageDecodeResult(
            data: data,
            format: type,
            declaredMimeType: declaredMime,
            base64: canonicalBase64,
            dataURL: dataURL(base64: canonicalBase64, mimeType: mime),
            byteCount: data.count
        )
    }

    // MARK: - AppKit（NSImage）

    /// 把 NSImage 转成指定格式的字节（PNG 无损；JPEG 使用 jpegQuality，范围 0...1）。
    @MainActor
    static func data(
        from image: NSImage,
        format: Base64ImageFormat,
        jpegQuality: CGFloat = 0.9
    ) throws -> Data {
        let rep = try bitmapRepresentation(from: image)
        let encoded: Data?
        switch format {
        case .png:
            encoded = rep.representation(using: .png, properties: [:])
        case .jpeg:
            let quality = min(max(jpegQuality, 0), 1)
            encoded = rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
        }
        guard let encoded, !encoded.isEmpty else {
            throw Base64ImageError.encodingFailed
        }
        return encoded
    }

    /// 把 NSImage 编码为 Base64 载荷。
    @MainActor
    static func encode(
        image: NSImage,
        format: Base64ImageFormat,
        jpegQuality: CGFloat = 0.9
    ) throws -> Base64ImagePayload {
        let data = try data(from: image, format: format, jpegQuality: jpegQuality)
        let base64 = data.base64EncodedString()
        return Base64ImagePayload(
            base64: base64,
            dataURL: dataURL(base64: base64, mimeType: format.mimeType),
            byteCount: data.count,
            format: format == .png ? .png : .jpeg
        )
    }

    /// 把 Base64 / data URL 解码为元数据与图片。输入不是合法 Base64 时抛错；
    /// 字节能解但不是图片时不抛错，元数据照常返回，`image` 为 `.failure(.invalidImageData)`。
    @MainActor
    static func decodeToImage(_ input: String) throws -> Base64ImageDecodedImage {
        let result = try decodeBase64(input)
        guard let image = NSImage(data: result.data),
              image.size.width > 0,
              image.size.height > 0 else {
            return Base64ImageDecodedImage(result: result, image: .failure(.invalidImageData))
        }
        return Base64ImageDecodedImage(result: result, image: .success(image))
    }

    @MainActor
    private static func bitmapRepresentation(from image: NSImage) throws -> NSBitmapImageRep {
        if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            return rep
        }
        var rect = NSRect(origin: .zero, size: image.size)
        if let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
            return NSBitmapImageRep(cgImage: cgImage)
        }
        throw Base64ImageError.encodingFailed
    }
}
