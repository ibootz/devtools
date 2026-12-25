import Foundation
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// 二维码纠错级别，`rawValue` 即 CoreImage 的纠错级别取值（L/M/Q/H）。
enum QRCodeCorrectionLevel: String, CaseIterable, Identifiable {
    case low = "L"
    case medium = "M"
    case quartile = "Q"
    case high = "H"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .low: return "L (7%)"
        case .medium: return "M (15%)"
        case .quartile: return "Q (25%)"
        case .high: return "H (30%)"
        }
    }
}

/// 生成二维码的参数。
struct QRCodeOptions {
    var correctionLevel: QRCodeCorrectionLevel
    var size: CGFloat
    var foregroundColor: NSColor
    var backgroundColor: NSColor

    init(
        correctionLevel: QRCodeCorrectionLevel = .medium,
        size: CGFloat = 512,
        foregroundColor: NSColor = .black,
        backgroundColor: NSColor = .white
    ) {
        self.correctionLevel = correctionLevel
        self.size = size
        self.foregroundColor = foregroundColor
        self.backgroundColor = backgroundColor
    }
}

enum QRCodeError: LocalizedError, Equatable {
    case emptyInput
    case invalidSize
    case generationFailed
    case imageDecodeFailed

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "输入内容不能为空"
        case .invalidSize:
            return "二维码尺寸不合法（需在 64 到 4096 像素之间，且足以容纳二维码模块）"
        case .generationFailed:
            return "二维码生成失败"
        case .imageDecodeFailed:
            return "无法解析图片数据"
        }
    }
}

/// 二维码生成与识别。涉及 NSImage / CIImage / CGImage，统一标记 `@MainActor`。
@MainActor
enum QRCodeLogic {
    static let minSize: CGFloat = 64
    static let maxSize: CGFloat = 4096

    private static let ciContext = CIContext()

    // MARK: - 生成

    /// 把文本生成二维码图片（NSImage，尺寸为 options.size × options.size）。
    static func generate(_ text: String, options: QRCodeOptions = QRCodeOptions()) throws -> NSImage {
        let cgImage = try generateCGImage(text, options: options)
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    /// 把文本生成二维码位图（CGImage）。
    ///
    /// 流程：`CIFilter.qrCodeGenerator()` 生成原始模块图 → `CIFilter.falseColor()` 套用前景/背景色
    /// → 用 `CGContext`（`interpolationQuality = .none`）按整数倍最近邻缩放并留出静区，保证像素锐利。
    static func generateCGImage(_ text: String, options: QRCodeOptions = QRCodeOptions()) throws -> CGImage {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw QRCodeError.emptyInput
        }
        guard options.size.isFinite, options.size >= minSize, options.size <= maxSize else {
            throw QRCodeError.invalidSize
        }
        guard let messageData = text.data(using: .utf8) else {
            throw QRCodeError.generationFailed
        }

        let qrFilter = CIFilter.qrCodeGenerator()
        qrFilter.message = messageData
        qrFilter.correctionLevel = options.correctionLevel.rawValue
        guard let qrOutput = qrFilter.outputImage else {
            throw QRCodeError.generationFailed
        }

        let colorFilter = CIFilter.falseColor()
        colorFilter.inputImage = qrOutput
        colorFilter.color0 = ciColor(from: options.foregroundColor)
        colorFilter.color1 = ciColor(from: options.backgroundColor)
        guard let colored = colorFilter.outputImage else {
            throw QRCodeError.generationFailed
        }

        let extent = colored.extent.integral
        guard extent.width > 0, extent.height > 0,
              let baseImage = ciContext.createCGImage(colored, from: extent) else {
            throw QRCodeError.generationFailed
        }

        let target = Int(options.size.rounded())
        let modules = max(baseImage.width, baseImage.height)
        // 四周至少留出 10% 宽度的静区（至少 2px），保证识别率并给背景色留出可见边缘。
        let margin = max(2, target / 10)
        let innerSide = target - margin * 2
        let scale = max(1, innerSide / max(modules, 1))
        let drawnSide = scale * modules
        guard drawnSide + 2 <= target else {
            throw QRCodeError.invalidSize
        }
        let offset = (target - drawnSide) / 2

        guard let context = CGContext(
            data: nil,
            width: target,
            height: target,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw QRCodeError.generationFailed
        }

        let canvas = CGRect(x: 0, y: 0, width: target, height: target)
        context.setFillColor(cgColor(from: options.backgroundColor, fallback: .white))
        context.fill(canvas)
        context.interpolationQuality = .none
        context.draw(baseImage, in: CGRect(x: offset, y: offset, width: drawnSide, height: drawnSide))

        guard let scaled = context.makeImage() else {
            throw QRCodeError.generationFailed
        }
        return scaled
    }

    // MARK: - 识别

    /// 从 NSImage 中识别二维码，返回所有二维码的文本（没有识别到返回空数组）。
    static func read(from image: NSImage) -> [String] {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return []
        }
        return read(from: cgImage)
    }

    /// 从 CGImage 中识别二维码，返回所有二维码的文本（没有识别到返回空数组）。
    static func read(from cgImage: CGImage) -> [String] {
        let ciImage = CIImage(cgImage: cgImage)
        guard let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: ciContext,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ) else {
            return []
        }
        let features = detector.features(in: ciImage)
        return features.compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }

    /// 从图片文件数据（PNG/JPEG/TIFF 等）中识别二维码。
    static func read(fromImageData data: Data) throws -> [String] {
        guard let image = NSImage(data: data) else {
            throw QRCodeError.imageDecodeFailed
        }
        return read(from: image)
    }

    // MARK: - 颜色转换

    private static func ciColor(from color: NSColor) -> CIColor {
        let rgb = color.usingColorSpace(.deviceRGB) ?? NSColor.black
        return CIColor(
            red: rgb.redComponent,
            green: rgb.greenComponent,
            blue: rgb.blueComponent,
            alpha: rgb.alphaComponent
        )
    }

    private static func cgColor(from color: NSColor, fallback: NSColor) -> CGColor {
        (color.usingColorSpace(.deviceRGB) ?? fallback).cgColor
    }
}
