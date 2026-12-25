import XCTest
import AppKit
@testable import DevTools

@MainActor
final class QRCodeTests: XCTestCase {
    private let defaultOptions = QRCodeOptions(correctionLevel: .medium, size: 512)

    func testGenerateImageSize() throws {
        let options = QRCodeOptions(correctionLevel: .medium, size: 256)
        let image = try QRCodeLogic.generate("Hello DevTools", options: options)
        XCTAssertEqual(image.size.width, 256, accuracy: 0.001)
        XCTAssertEqual(image.size.height, 256, accuracy: 0.001)

        let cgImage = try QRCodeLogic.generateCGImage("Hello DevTools", options: options)
        XCTAssertEqual(cgImage.width, 256)
        XCTAssertEqual(cgImage.height, 256)
    }

    func testRoundTripScan() throws {
        let text = "https://example.com/devtools?q=二维码"
        let image = try QRCodeLogic.generate(text, options: defaultOptions)
        XCTAssertEqual(QRCodeLogic.read(from: image), [text])

        let cgImage = try QRCodeLogic.generateCGImage(text, options: defaultOptions)
        XCTAssertEqual(QRCodeLogic.read(from: cgImage), [text])
    }

    func testEmptyInputThrows() {
        XCTAssertThrowsError(try QRCodeLogic.generate("")) { error in
            XCTAssertEqual(error as? QRCodeError, .emptyInput)
        }
        XCTAssertThrowsError(try QRCodeLogic.generate("   \n\t  ")) { error in
            XCTAssertEqual(error as? QRCodeError, .emptyInput)
        }
        XCTAssertThrowsError(try QRCodeLogic.generateCGImage("")) { error in
            XCTAssertEqual(error as? QRCodeError, .emptyInput)
        }
    }

    func testInvalidSizeThrows() {
        XCTAssertThrowsError(try QRCodeLogic.generate("abc", options: QRCodeOptions(size: 0))) { error in
            XCTAssertEqual(error as? QRCodeError, .invalidSize)
        }
        XCTAssertThrowsError(try QRCodeLogic.generate("abc", options: QRCodeOptions(size: -10))) { error in
            XCTAssertEqual(error as? QRCodeError, .invalidSize)
        }
        XCTAssertThrowsError(try QRCodeLogic.generate("abc", options: QRCodeOptions(size: 10_000))) { error in
            XCTAssertEqual(error as? QRCodeError, .invalidSize)
        }
    }

    func testCorrectionLevels() throws {
        let text = "Correction Level Test 1234567890"
        let low = try QRCodeLogic.generateCGImage(text, options: QRCodeOptions(correctionLevel: .low, size: 512))
        let high = try QRCodeLogic.generateCGImage(text, options: QRCodeOptions(correctionLevel: .high, size: 512))
        let lowData = low.dataProvider?.data as Data?
        let highData = high.dataProvider?.data as Data?
        XCTAssertNotNil(lowData)
        XCTAssertNotNil(highData)
        XCTAssertNotEqual(lowData, highData)

        for level in QRCodeCorrectionLevel.allCases {
            let image = try QRCodeLogic.generate(text, options: QRCodeOptions(correctionLevel: level, size: 512))
            XCTAssertEqual(QRCodeLogic.read(from: image), [text], "纠错级别 \(level.rawValue) 应能识别回原文")
        }
    }

    func testNoQRCodeImageReturnsEmpty() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: 64,
            height: 64,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let blank = try XCTUnwrap(context.makeImage())
        XCTAssertEqual(QRCodeLogic.read(from: blank), [])

        let nsImage = NSImage(cgImage: blank, size: NSSize(width: 64, height: 64))
        XCTAssertEqual(QRCodeLogic.read(from: nsImage), [])
    }

    func testCustomColorsAndBackgroundPixel() throws {
        let options = QRCodeOptions(
            correctionLevel: .medium,
            size: 256,
            foregroundColor: NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1),
            backgroundColor: NSColor(deviceRed: 1, green: 1, blue: 1, alpha: 1)
        )
        let cgImage = try QRCodeLogic.generateCGImage("Colors", options: options)

        let corner = try XCTUnwrap(pixel(in: cgImage, x: 0, y: 0))
        XCTAssertGreaterThan(corner.r, 240)
        XCTAssertGreaterThan(corner.g, 240)
        XCTAssertGreaterThan(corner.b, 240)

        let data = try XCTUnwrap(cgImage.dataProvider?.data as Data?)
        let bpp = cgImage.bitsPerPixel / 8
        var foundRed = false
        for y in stride(from: 0, to: cgImage.height, by: 2) {
            if foundRed { break }
            for x in stride(from: 0, to: cgImage.width, by: 2) {
                let offset = y * cgImage.bytesPerRow + x * bpp
                if offset + 3 < data.count,
                   data[offset] > 200, data[offset + 1] < 80, data[offset + 2] < 80 {
                    foundRed = true
                    break
                }
            }
        }
        XCTAssertTrue(foundRed, "前景色应渲染为红色系")
        XCTAssertEqual(QRCodeLogic.read(from: cgImage), ["Colors"])
    }

    func testDecodeInvalidImageDataThrows() {
        let data = Data([0x00, 0x01, 0x02, 0x03])
        XCTAssertThrowsError(try QRCodeLogic.read(fromImageData: data)) { error in
            XCTAssertEqual(error as? QRCodeError, .imageDecodeFailed)
        }
    }

    func testDecodeFromPNGData() throws {
        let text = "PNG roundtrip"
        let image = try QRCodeLogic.generate(text, options: QRCodeOptions(size: 256))
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        XCTAssertEqual(try QRCodeLogic.read(fromImageData: png), [text])
    }

    private func pixel(in image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8)? {
        guard let data = image.dataProvider?.data as Data?,
              image.bitsPerPixel >= 32,
              x >= 0, y >= 0, x < image.width, y < image.height else { return nil }
        let offset = y * image.bytesPerRow + x * (image.bitsPerPixel / 8)
        guard offset + 3 < data.count else { return nil }
        return (data[offset], data[offset + 1], data[offset + 2], data[offset + 3])
    }
}
