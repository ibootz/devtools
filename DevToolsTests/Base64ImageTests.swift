import XCTest
import AppKit
@testable import DevTools

@MainActor
final class Base64ImageTests: XCTestCase {

    /// 1×1 透明像素 PNG（70 字节）的 Base64 常量。
    private static let onePixelPNGBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    func testDetectImageTypeMagicNumbers() {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00])
        XCTAssertEqual(Base64ImageLogic.detectImageType(data: png), .png)

        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
        XCTAssertEqual(Base64ImageLogic.detectImageType(data: jpeg), .jpeg)

        XCTAssertEqual(Base64ImageLogic.detectImageType(data: Data("GIF87a".utf8)), .gif)
        XCTAssertEqual(Base64ImageLogic.detectImageType(data: Data("GIF89a".utf8)), .gif)

        let webp = Data("RIFF".utf8) + Data([0x24, 0x00, 0x00, 0x00]) + Data("WEBP".utf8) + Data([0x56, 0x50])
        XCTAssertEqual(Base64ImageLogic.detectImageType(data: webp), .webp)

        let bmp = Data([0x42, 0x4D, 0x36, 0x00, 0x00, 0x00])
        XCTAssertEqual(Base64ImageLogic.detectImageType(data: bmp), .bmp)

        XCTAssertEqual(Base64ImageLogic.detectImageType(data: Data()), .unknown)
        XCTAssertEqual(Base64ImageLogic.detectImageType(data: Data([0x89, 0x50])), .unknown)
        XCTAssertEqual(Base64ImageLogic.detectImageType(data: Data("RIFFxxxxWAVE".utf8)), .unknown)
        XCTAssertEqual(Base64ImageLogic.detectImageType(data: Data("hello world".utf8)), .unknown)
    }

    func testDecodeBase64RawAndDataURL() throws {
        let raw = try Base64ImageLogic.decodeBase64(Self.onePixelPNGBase64)
        XCTAssertEqual(raw.format, .png)
        XCTAssertEqual(raw.byteCount, 70)
        XCTAssertEqual(raw.data.count, 70)
        XCTAssertEqual(Array(raw.data.prefix(8)), Self.pngSignature)
        XCTAssertNil(raw.declaredMimeType)
        XCTAssertEqual(raw.base64, Self.onePixelPNGBase64)
        XCTAssertEqual(raw.dataURL, "data:image/png;base64,\(Self.onePixelPNGBase64)")

        let dataURLInput = "data:image/png;base64,\(Self.onePixelPNGBase64)"
        let fromDataURL = try Base64ImageLogic.decodeBase64(dataURLInput)
        XCTAssertEqual(fromDataURL.data, raw.data)
        XCTAssertEqual(fromDataURL.format, .png)
        XCTAssertEqual(fromDataURL.declaredMimeType, "image/png")

        // 大写协议头 + 空白换行也要能解码
        let chunked = stride(from: 0, to: Self.onePixelPNGBase64.count, by: 20).map { offset -> String in
            let start = Self.onePixelPNGBase64.index(Self.onePixelPNGBase64.startIndex, offsetBy: offset)
            let end = Self.onePixelPNGBase64.index(start, offsetBy: 20, limitedBy: Self.onePixelPNGBase64.endIndex) ?? Self.onePixelPNGBase64.endIndex
            return String(Self.onePixelPNGBase64[start..<end])
        }.joined(separator: "\n")
        let spaced = try Base64ImageLogic.decodeBase64("  DATA:IMAGE/PNG;BASE64,\n\(chunked)\n")
        XCTAssertEqual(spaced.data, raw.data)
        XCTAssertEqual(spaced.declaredMimeType, "image/png")
    }

    func testDecodeInvalidInputs() {
        XCTAssertThrowsError(try Base64ImageLogic.decodeBase64("")) { error in
            XCTAssertEqual(error as? Base64ImageError, .emptyInput)
        }
        XCTAssertThrowsError(try Base64ImageLogic.decodeBase64("   \n")) { error in
            XCTAssertEqual(error as? Base64ImageError, .emptyInput)
        }
        XCTAssertThrowsError(try Base64ImageLogic.decodeBase64("not base64!!!")) { error in
            XCTAssertEqual(error as? Base64ImageError, .invalidBase64)
        }
        XCTAssertThrowsError(try Base64ImageLogic.decodeBase64("data:image/png,abc")) { error in
            XCTAssertEqual(error as? Base64ImageError, .invalidBase64)
        }
        XCTAssertThrowsError(try Base64ImageLogic.decodeBase64("data:image/png;base64")) { error in
            XCTAssertEqual(error as? Base64ImageError, .invalidBase64)
        }
        XCTAssertThrowsError(try Base64ImageLogic.decodeBase64("data:image/png;base64,")) { error in
            XCTAssertEqual(error as? Base64ImageError, .emptyInput)
        }
        XCTAssertThrowsError(try Base64ImageLogic.decodeBase64("a")) { error in
            XCTAssertEqual(error as? Base64ImageError, .invalidBase64)
        }

        // 语法合法的 Base64 但内容不是图片：纯解码保留字节，转 NSImage 时报错
        XCTAssertEqual(try? Base64ImageLogic.decodeBase64("AAAA").format, .unknown)
        XCTAssertThrowsError(try Base64ImageLogic.decodeToImage("AAAA").image.get()) { error in
            XCTAssertEqual(error as? Base64ImageError, .invalidImageData)
        }
    }

    /// 字节能解但不是图片：元数据照常返回，只有图片部分失败。
    func testDecodeToImageKeepsMetadataForNonImageData() throws {
        let decoded = try Base64ImageLogic.decodeToImage("data:image/png;base64,AAAA")
        XCTAssertEqual(decoded.result.format, .unknown)
        XCTAssertEqual(decoded.result.byteCount, 3)
        XCTAssertEqual(decoded.result.declaredMimeType, "image/png")
        XCTAssertThrowsError(try decoded.image.get()) { error in
            XCTAssertEqual(error as? Base64ImageError, .invalidImageData)
        }

        let png = try Base64ImageLogic.decodeToImage(Self.onePixelPNGBase64)
        XCTAssertEqual(png.result, try Base64ImageLogic.decodeBase64(Self.onePixelPNGBase64))

        // 连 Base64 都不合法时整体抛错
        XCTAssertThrowsError(try Base64ImageLogic.decodeToImage("not base64!!!")) { error in
            XCTAssertEqual(error as? Base64ImageError, .invalidBase64)
        }
    }

    func testEncodeData() throws {
        let pngData = try XCTUnwrap(Data(base64Encoded: Self.onePixelPNGBase64))
        let payload = Base64ImageLogic.encodeData(pngData)
        XCTAssertEqual(payload.format, .png)
        XCTAssertEqual(payload.byteCount, 70)
        XCTAssertEqual(payload.base64, Self.onePixelPNGBase64)
        XCTAssertEqual(payload.dataURL, "data:image/png;base64,\(Self.onePixelPNGBase64)")

        let plain = Base64ImageLogic.encodeData(Data("hello".utf8))
        XCTAssertEqual(plain.format, .unknown)
        XCTAssertEqual(plain.base64, "aGVsbG8=")
        XCTAssertEqual(plain.dataURL, "data:application/octet-stream;base64,aGVsbG8=")

        let explicit = Base64ImageLogic.encodeData(pngData, mimeType: "image/x-custom")
        XCTAssertEqual(explicit.dataURL, "data:image/x-custom;base64,\(Self.onePixelPNGBase64)")
    }

    func testPNGRoundTripFromEmbeddedConstant() throws {
        let image = try Base64ImageLogic.decodeToImage(Self.onePixelPNGBase64).image.get()
        XCTAssertEqual(image.size.width, 1)
        XCTAssertEqual(image.size.height, 1)

        let payload = try Base64ImageLogic.encode(image: image, format: .png)
        XCTAssertEqual(payload.format, .png)
        XCTAssertTrue(payload.dataURL.hasPrefix("data:image/png;base64,"))
        XCTAssertGreaterThan(payload.byteCount, 0)

        let decoded = try Base64ImageLogic.decodeBase64(payload.dataURL)
        XCTAssertEqual(decoded.format, .png)
        XCTAssertEqual(Array(decoded.data.prefix(8)), Self.pngSignature)
        XCTAssertEqual(decoded.byteCount, payload.byteCount)

        let roundTripped = try Base64ImageLogic.decodeToImage(payload.base64).image.get()
        XCTAssertEqual(roundTripped.size.width, 1)
        XCTAssertEqual(roundTripped.size.height, 1)
    }

    func testJPEGRoundTripFromEmbeddedConstant() throws {
        let image = try Base64ImageLogic.decodeToImage(Self.onePixelPNGBase64).image.get()

        let payload = try Base64ImageLogic.encode(image: image, format: .jpeg, jpegQuality: 0.8)
        XCTAssertEqual(payload.format, .jpeg)
        XCTAssertTrue(payload.dataURL.hasPrefix("data:image/jpeg;base64,"))
        XCTAssertGreaterThan(payload.byteCount, 0)

        let decoded = try Base64ImageLogic.decodeBase64(payload.dataURL)
        XCTAssertEqual(decoded.format, .jpeg)
        XCTAssertEqual(decoded.declaredMimeType, "image/jpeg")
        XCTAssertEqual(Array(decoded.data.prefix(3)), [0xFF, 0xD8, 0xFF])

        let roundTripped = try Base64ImageLogic.decodeToImage(payload.dataURL).image.get()
        XCTAssertEqual(roundTripped.size.width, 1)
        XCTAssertEqual(roundTripped.size.height, 1)

        // 低质量 JPEG 的字节数不应超过高质量 JPEG
        let low = try Base64ImageLogic.encode(image: image, format: .jpeg, jpegQuality: 0.1)
        let high = try Base64ImageLogic.encode(image: image, format: .jpeg, jpegQuality: 1.0)
        XCTAssertLessThanOrEqual(low.byteCount, high.byteCount)
    }
}
