import XCTest
@testable import DevTools

final class ColorToolsTests: XCTestCase {

    // MARK: - 辅助

    private func assertColor(
        _ color: ColorValue,
        r: Double,
        g: Double,
        b: Double,
        a: Double = 1,
        accuracy: Double = 1e-9,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(color.red, r, accuracy: accuracy, "red 不符", file: file, line: line)
        XCTAssertEqual(color.green, g, accuracy: accuracy, "green 不符", file: file, line: line)
        XCTAssertEqual(color.blue, b, accuracy: accuracy, "blue 不符", file: file, line: line)
        XCTAssertEqual(color.alpha, a, accuracy: accuracy, "alpha 不符", file: file, line: line)
    }

    private func assertColorError(
        _ input: String,
        matches predicate: (ColorToolsError) -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try ColorToolsLogic.parse(input), "应拒绝：\(input)", file: file, line: line) { error in
            guard let colorError = error as? ColorToolsError, predicate(colorError) else {
                XCTFail("\(input) 抛出了非预期错误：\(error)", file: file, line: line)
                return
            }
        }
    }

    // MARK: - 解析

    func testParseHexFormats() throws {
        let short = try ColorToolsLogic.parse("#f00")
        assertColor(short, r: 255, g: 0, b: 0, a: 1)

        let shortAlpha = try ColorToolsLogic.parse("#f008")
        assertColor(shortAlpha, r: 255, g: 0, b: 0, a: 136.0 / 255.0)

        let full = try ColorToolsLogic.parse("#336699")
        XCTAssertEqual(full, ColorValue(red: 51, green: 102, blue: 153, alpha: 1))
        XCTAssertEqual(try ColorToolsLogic.parse("336699"), full)
        XCTAssertEqual(try ColorToolsLogic.parse("  #336699  "), full)
        XCTAssertEqual(try ColorToolsLogic.parse("#AbCdEf"), ColorValue(red: 171, green: 205, blue: 239))

        let upper = try ColorToolsLogic.parse("#AABBCC")
        XCTAssertEqual(upper, ColorValue(red: 170, green: 187, blue: 204))

        let long = try ColorToolsLogic.parse("#33669980")
        assertColor(long, r: 51, g: 102, b: 153, a: 128.0 / 255.0)
        XCTAssertEqual(ColorToolsLogic.hexString(long, includeAlpha: true), "#33669980")
        XCTAssertEqual(ColorToolsLogic.hexString(long), "#336699")

        XCTAssertThrowsError(try ColorToolsLogic.parse("#12"))
        XCTAssertThrowsError(try ColorToolsLogic.parse("#12345"))
        XCTAssertThrowsError(try ColorToolsLogic.parse("#1234567"))
        XCTAssertThrowsError(try ColorToolsLogic.parse("#GGGGGG"))
        XCTAssertThrowsError(try ColorToolsLogic.parse("#"))
    }

    func testParseRGBFunctions() throws {
        let rgb = try ColorToolsLogic.parse("rgb(255, 0, 0)")
        XCTAssertEqual(rgb, ColorValue(red: 255, green: 0, blue: 0))

        let rgba = try ColorToolsLogic.parse("rgba(51, 102, 153, 0.5)")
        assertColor(rgba, r: 51, g: 102, b: 153, a: 0.5)

        let percent = try ColorToolsLogic.parse("rgb(100%, 0%, 0%)")
        assertColor(percent, r: 255, g: 0, b: 0, a: 1)

        let css4 = try ColorToolsLogic.parse("rgb(255 0 0 / 50%)")
        assertColor(css4, r: 255, g: 0, b: 0, a: 0.5)

        let spaced = try ColorToolsLogic.parse("RGB( 51 , 102 , 153 )")
        XCTAssertEqual(ColorToolsLogic.hexString(spaced), "#336699")

        assertColorError("rgb(256, 0, 0)") { error in
            if case .outOfRange = error { return true } else { return false }
        }
        assertColorError("rgba(0, 0, 0, 1.5)") { error in
            if case .outOfRange = error { return true } else { return false }
        }
        assertColorError("rgb(1, 2)") { error in
            if case .invalidValue = error { return true } else { return false }
        }
        assertColorError("rgb(1, 2, 3, 4, 5)") { error in
            if case .invalidValue = error { return true } else { return false }
        }
        assertColorError("rgb(a, b, c)") { error in
            if case .invalidValue = error { return true } else { return false }
        }
        assertColorError("rgb(1, 2, 3") { error in
            if case .unrecognizedFormat = error { return true } else { return false }
        }
    }

    func testParseHSLAndHSV() throws {
        let hsl = try ColorToolsLogic.parse("hsl(210, 50%, 40%)")
        assertColor(hsl, r: 51, g: 102, b: 153, a: 1)

        let red = try ColorToolsLogic.parse("hsl(0, 100%, 50%)")
        assertColor(red, r: 255, g: 0, b: 0, a: 1)

        let hsla = try ColorToolsLogic.parse("hsla(210, 50%, 40%, 0.25)")
        assertColor(hsla, r: 51, g: 102, b: 153, a: 0.25)

        let hsv = try ColorToolsLogic.parse("hsv(210, 66.7%, 60%)")
        assertColor(hsv, r: 51, g: 102, b: 153, accuracy: 0.5)
        XCTAssertEqual(ColorToolsLogic.hexString(hsv), "#336699")

        let hsvAlpha = try ColorToolsLogic.parse("hsva(0, 100%, 100%, 50%)")
        assertColor(hsvAlpha, r: 255, g: 0, b: 0, a: 0.5)

        // 色相环绕：360° 等价于 0°
        let wrapped = try ColorToolsLogic.parse("hsl(360, 100%, 50%)")
        assertColor(wrapped, r: 255, g: 0, b: 0, a: 1)

        // deg / ° 后缀与 CSS4 空格语法
        XCTAssertEqual(ColorToolsLogic.hexString(try ColorToolsLogic.parse("hsl(210deg, 50%, 40%)")), "#336699")
        XCTAssertEqual(ColorToolsLogic.hexString(try ColorToolsLogic.parse("hsl(210°, 50%, 40%)")), "#336699")
        XCTAssertEqual(ColorToolsLogic.hexString(try ColorToolsLogic.parse("HSL(210 50% 40%)")), "#336699")

        assertColorError("hsl(0, 101%, 50%)") { error in
            if case .outOfRange = error { return true } else { return false }
        }
        assertColorError("hsv(0, 50%, 150%)") { error in
            if case .outOfRange = error { return true } else { return false }
        }
        assertColorError("hsl(0, 50)") { error in
            if case .invalidValue = error { return true } else { return false }
        }
        assertColorError("hsl(0, 50%, 50%, 2)") { error in
            if case .outOfRange = error { return true } else { return false }
        }
    }

    func testKnownColorDescriptions() throws {
        let red = ColorToolsLogic.describe(try ColorToolsLogic.parse("#FF0000"))
        XCTAssertEqual(red.hex, "#FF0000")
        XCTAssertEqual(red.hexWithAlpha, "#FF0000FF")
        XCTAssertEqual(red.rgb, "rgb(255, 0, 0)")
        XCTAssertEqual(red.rgba, "rgba(255, 0, 0, 1)")
        XCTAssertEqual(red.hsl, "hsl(0, 100%, 50%)")
        XCTAssertEqual(red.hsv, "hsv(0, 100%, 100%)")
        XCTAssertEqual(red.cmyk, "cmyk(0%, 100%, 100%, 0%)")

        let blueish = ColorToolsLogic.describe(try ColorToolsLogic.parse("#336699"))
        XCTAssertEqual(blueish.hex, "#336699")
        XCTAssertEqual(blueish.hexWithAlpha, "#336699FF")
        XCTAssertEqual(blueish.rgb, "rgb(51, 102, 153)")
        XCTAssertEqual(blueish.rgba, "rgba(51, 102, 153, 1)")
        XCTAssertEqual(blueish.hsl, "hsl(210, 50%, 40%)")
        XCTAssertEqual(blueish.hsv, "hsv(210, 66.7%, 60%)")
        XCTAssertEqual(blueish.cmyk, "cmyk(66.7%, 33.3%, 0%, 40%)")

        let green = ColorToolsLogic.describe(try ColorToolsLogic.parse("#00FF00"))
        XCTAssertEqual(green.hex, "#00FF00")
        XCTAssertEqual(green.hsl, "hsl(120, 100%, 50%)")
        XCTAssertEqual(green.hsv, "hsv(120, 100%, 100%)")
        XCTAssertEqual(green.cmyk, "cmyk(100%, 0%, 100%, 0%)")

        let black = ColorToolsLogic.describe(ColorValue(red: 0, green: 0, blue: 0))
        XCTAssertEqual(black.hex, "#000000")
        XCTAssertEqual(black.hsl, "hsl(0, 0%, 0%)")
        XCTAssertEqual(black.hsv, "hsv(0, 0%, 0%)")
        XCTAssertEqual(black.cmyk, "cmyk(0%, 0%, 0%, 100%)")

        let white = ColorToolsLogic.describe(ColorValue(red: 255, green: 255, blue: 255))
        XCTAssertEqual(white.hex, "#FFFFFF")
        XCTAssertEqual(white.hsl, "hsl(0, 0%, 100%)")
        XCTAssertEqual(white.hsv, "hsv(0, 0%, 100%)")
        XCTAssertEqual(white.cmyk, "cmyk(0%, 0%, 0%, 0%)")
    }

    func testAlphaPreserved() throws {
        let color = try ColorToolsLogic.parse("#FF000080")
        assertColor(color, r: 255, g: 0, b: 0, a: 128.0 / 255.0)
        let described = ColorToolsLogic.describe(color)
        XCTAssertEqual(described.hex, "#FF000080")
        XCTAssertEqual(described.hexWithAlpha, "#FF000080")
        XCTAssertEqual(described.rgb, "rgb(255, 0, 0)")
        XCTAssertEqual(described.rgba, "rgba(255, 0, 0, 0.502)")
        XCTAssertEqual(described.hsl, "hsl(0, 100%, 50%)")
        XCTAssertEqual(described.hsv, "hsv(0, 100%, 100%)")

        let half = try ColorToolsLogic.parse("rgba(51, 102, 153, 0.5)")
        XCTAssertEqual(ColorToolsLogic.describe(half).hex, "#33669980")
        XCTAssertEqual(ColorToolsLogic.hexString(half, includeAlpha: true), "#33669980")
        XCTAssertEqual(ColorToolsLogic.hexString(half), "#336699")
        XCTAssertEqual(ColorToolsLogic.rgbaString(half), "rgba(51, 102, 153, 0.5)")
        XCTAssertEqual(ColorToolsLogic.rgbString(half), "rgb(51, 102, 153)")

        let transparent = try ColorToolsLogic.parse("#00000000")
        XCTAssertEqual(transparent.alpha, 0)
        XCTAssertEqual(ColorToolsLogic.describe(transparent).hex, "#00000000")
        XCTAssertEqual(ColorToolsLogic.rgbaString(transparent), "rgba(0, 0, 0, 0)")

        let fromHSL = ColorToolsLogic.color(fromHSL: 210, saturation: 50, lightness: 40, alpha: 0.25)
        XCTAssertEqual(fromHSL.alpha, 0.25)
        XCTAssertEqual(ColorToolsLogic.describe(fromHSL).hex, "#33669940")

        let fromHSV = ColorToolsLogic.color(fromHSV: 0, saturation: 100, value: 100, alpha: 0.75)
        XCTAssertEqual(fromHSV.alpha, 0.75)
        XCTAssertEqual(ColorToolsLogic.hexString(fromHSV, includeAlpha: true), "#FF0000BF")
    }

    func testComponentConverters() {
        let color = ColorValue(red: 51, green: 102, blue: 153)

        let hsl = ColorToolsLogic.hsl(color)
        XCTAssertEqual(hsl.hue, 210, accuracy: 1e-9)
        XCTAssertEqual(hsl.saturation, 50, accuracy: 1e-9)
        XCTAssertEqual(hsl.lightness, 40, accuracy: 1e-9)

        let hsv = ColorToolsLogic.hsv(color)
        XCTAssertEqual(hsv.hue, 210, accuracy: 1e-9)
        XCTAssertEqual(hsv.saturation, 200.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(hsv.value, 60, accuracy: 1e-9)

        let cmyk = ColorToolsLogic.cmyk(color)
        XCTAssertEqual(cmyk.cyan, 200.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(cmyk.magenta, 100.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(cmyk.yellow, 0, accuracy: 1e-9)
        XCTAssertEqual(cmyk.key, 40, accuracy: 1e-9)

        let red = ColorToolsLogic.hsl(ColorValue(red: 255, green: 0, blue: 0))
        XCTAssertEqual(red.hue, 0, accuracy: 1e-9)
        XCTAssertEqual(red.saturation, 100, accuracy: 1e-9)
        XCTAssertEqual(red.lightness, 50, accuracy: 1e-9)

        let green = ColorToolsLogic.hsv(ColorValue(red: 0, green: 255, blue: 0))
        XCTAssertEqual(green.hue, 120, accuracy: 1e-9)
        XCTAssertEqual(green.saturation, 100, accuracy: 1e-9)
        XCTAssertEqual(green.value, 100, accuracy: 1e-9)

        XCTAssertEqual(ColorToolsLogic.cmyk(ColorValue(red: 0, green: 0, blue: 0)), CMYKComponents(cyan: 0, magenta: 0, yellow: 0, key: 100))
        XCTAssertEqual(ColorToolsLogic.cmyk(ColorValue(red: 255, green: 255, blue: 255)), CMYKComponents(cyan: 0, magenta: 0, yellow: 0, key: 0))
        XCTAssertEqual(ColorToolsLogic.hsl(ColorValue(red: 128, green: 128, blue: 128)).saturation, 0, accuracy: 1e-9)

        // ColorValue 钳制越界分量
        let clamped = ColorValue(red: 300, green: -5, blue: 128, alpha: 2)
        XCTAssertEqual(clamped.red, 255)
        XCTAssertEqual(clamped.green, 0)
        XCTAssertEqual(clamped.blue, 128)
        XCTAssertEqual(clamped.alpha, 1)
    }

    func testConstructFromHSLAndHSV() {
        let green = ColorToolsLogic.color(fromHSL: 120, saturation: 100, lightness: 25)
        assertColor(green, r: 0, g: 127.5, b: 0, a: 1)

        let blue = ColorToolsLogic.color(fromHSV: 240, saturation: 100, value: 100)
        assertColor(blue, r: 0, g: 0, b: 255, a: 1)

        let roundTripHSL = ColorToolsLogic.color(fromHSL: 210, saturation: 50, lightness: 40)
        assertColor(roundTripHSL, r: 51, g: 102, b: 153, a: 1)
        XCTAssertEqual(ColorToolsLogic.hexString(roundTripHSL), "#336699")

        let roundTripHSV = ColorToolsLogic.color(fromHSV: 210, saturation: 200.0 / 3.0, value: 60)
        assertColor(roundTripHSV, r: 51, g: 102, b: 153, a: 1)

        // 负角度环绕：-30° == 330°
        let negative = ColorToolsLogic.color(fromHSL: -30, saturation: 100, lightness: 50)
        let positive = ColorToolsLogic.color(fromHSL: 330, saturation: 100, lightness: 50)
        XCTAssertEqual(negative.red, positive.red, accuracy: 1e-9)
        XCTAssertEqual(negative.green, positive.green, accuracy: 1e-9)
        XCTAssertEqual(negative.blue, positive.blue, accuracy: 1e-9)
        assertColor(negative, r: 255, g: 0, b: 127.5, a: 1)
    }

    func testInvalidInputsThrow() {
        XCTAssertThrowsError(try ColorToolsLogic.parse("")) { error in
            XCTAssertEqual(error as? ColorToolsError, .emptyInput)
        }
        XCTAssertThrowsError(try ColorToolsLogic.parse("   \t\n ")) { error in
            XCTAssertEqual(error as? ColorToolsError, .emptyInput)
        }

        assertColorError("not-a-color") { error in
            if case .unrecognizedFormat = error { return true } else { return false }
        }
        assertColorError("#12345") { error in
            if case .invalidHex = error { return true } else { return false }
        }
        assertColorError("rgb(1, 2, 3)extra") { error in
            if case .unrecognizedFormat = error { return true } else { return false }
        }
        assertColorError("rgb(1, 2, 3, 4, 5, 6)") { error in
            if case .invalidValue = error { return true } else { return false }
        }
        assertColorError("rgba(0, 0, 0, -0.1)") { error in
            if case .outOfRange = error { return true } else { return false }
        }
        assertColorError("rgb(-1, 0, 0)") { error in
            if case .outOfRange = error { return true } else { return false }
        }
        assertColorError("rgb(0, 0, 101%)") { error in
            if case .outOfRange = error { return true } else { return false }
        }
        XCTAssertNoThrow(try ColorToolsLogic.parse("hsl(0, 50%, 50%)"))
    }

    func testToolMetadata() {
        let tool = ColorToolsTool.tool
        XCTAssertEqual(tool.id, "colortools")
        XCTAssertEqual(tool.name, "颜色转换器")
        XCTAssertEqual(tool.subtitle, "在 HEX、RGB、HSL、HSV、CMYK 之间转换颜色")
        XCTAssertEqual(tool.icon, "paintpalette")
        XCTAssertEqual(tool.category, .inspector)
        XCTAssertEqual(tool.keywords, ["Color", "HEX", "RGB", "HSL", "颜色"])
    }

    /// CSS `<angle>` 的四种单位：180deg = 200grad = πrad = 0.5turn。
    func testHueAngleUnits() throws {
        for hue in ["180", "180deg", "200grad", "3.14159265358979rad", "0.5turn", "-0.5turn", "1.5TURN"] {
            let color = try ColorToolsLogic.parse("hsl(\(hue) 100% 50%)")
            assertColor(color, r: 0, g: 255, b: 255, accuracy: 1e-6)
            assertColor(try ColorToolsLogic.parse("hsv(\(hue), 100%, 100%)"), r: 0, g: 255, b: 255, accuracy: 1e-6)
        }
        for hue in ["turn", "1turns", "1e308turn"] {
            assertColorError("hsl(\(hue) 100% 50%)") { error in
                if case .invalidValue = error { return true } else { return false }
            }
        }
    }
}
