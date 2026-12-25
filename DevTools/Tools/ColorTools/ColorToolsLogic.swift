import Foundation

/// 颜色解析/转换错误。
enum ColorToolsError: Error, LocalizedError, Equatable {
    case emptyInput
    case unrecognizedFormat(String)
    case invalidHex(String)
    case invalidValue(String)
    case outOfRange(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "请输入颜色值"
        case .unrecognizedFormat(let text):
            return "无法识别的颜色格式：\(text)"
        case .invalidHex(let text):
            return "无效的 HEX 颜色：\(text)"
        case .invalidValue(let reason):
            return "无效的颜色参数：\(reason)"
        case .outOfRange(let reason):
            return "颜色参数超出范围：\(reason)"
        }
    }
}

/// RGBA 颜色：red/green/blue 为 0...255，alpha 为 0...1。
struct ColorValue: Equatable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = min(max(red, 0), 255)
        self.green = min(max(green, 0), 255)
        self.blue = min(max(blue, 0), 255)
        self.alpha = min(max(alpha, 0), 1)
    }
}

/// HSL 分量：hue 0...<360，saturation / lightness 0...100。
struct HSLComponents: Equatable {
    let hue: Double
    let saturation: Double
    let lightness: Double
}

/// HSV 分量：hue 0...<360，saturation / value 0...100。
struct HSVComponents: Equatable {
    let hue: Double
    let saturation: Double
    let value: Double
}

/// CMYK 分量：各通道 0...100。
struct CMYKComponents: Equatable {
    let cyan: Double
    let magenta: Double
    let yellow: Double
    let key: Double
}

/// 一种颜色的全部可读表示。
struct ColorDescriptions: Equatable {
    /// 不透明时为 #RRGGBB，带透明度时为 #RRGGBBAA。
    let hex: String
    /// 恒为 #RRGGBBAA。
    let hexWithAlpha: String
    let rgb: String
    let rgba: String
    let hsl: String
    let hsv: String
    let cmyk: String
}

/// 纯函数：颜色字符串解析与多格式转换。
enum ColorToolsLogic {

    // MARK: - 解析

    /// 解析 HEX（#rgb / #rgba / #rrggbb / #rrggbbaa，可省略 #）、rgb()/rgba()、hsl()/hsla()、hsv()/hsva()。
    static func parse(_ input: String) throws -> ColorValue {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ColorToolsError.emptyInput }
        let lower = text.lowercased()
        if lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(") {
            return try parseRGBFunction(text)
        }
        if lower.hasPrefix("hsl(") || lower.hasPrefix("hsla(") {
            return try parseHSLFunction(text)
        }
        if lower.hasPrefix("hsv(") || lower.hasPrefix("hsva(") {
            return try parseHSVFunction(text)
        }
        return try parseHex(text)
    }

    private static func parseHex(_ text: String) throws -> ColorValue {
        var hex = text
        if hex.hasPrefix("#") { hex.removeFirst() }
        let hexDigits = hex.allSatisfy { $0.isHexDigit }
        guard hexDigits, [3, 4, 6, 8].contains(hex.count) else {
            if hexDigits && !hex.isEmpty {
                throw ColorToolsError.invalidHex(text)
            }
            throw ColorToolsError.unrecognizedFormat(text)
        }
        let chars = Array(hex)
        func nibble(_ index: Int) -> Double {
            Double(chars[index].hexDigitValue ?? 0)
        }
        func byte(_ index: Int) -> Double {
            nibble(index) * 16 + nibble(index + 1)
        }
        switch chars.count {
        case 3:
            return ColorValue(
                red: nibble(0) * 17,
                green: nibble(1) * 17,
                blue: nibble(2) * 17
            )
        case 4:
            return ColorValue(
                red: nibble(0) * 17,
                green: nibble(1) * 17,
                blue: nibble(2) * 17,
                alpha: nibble(3) * 17 / 255
            )
        case 6:
            return ColorValue(red: byte(0), green: byte(2), blue: byte(4))
        default:
            return ColorValue(
                red: byte(0),
                green: byte(2),
                blue: byte(4),
                alpha: byte(6) / 255
            )
        }
    }

    private static func parseRGBFunction(_ text: String) throws -> ColorValue {
        let tokens = try functionArguments(text)
        guard tokens.count == 3 || tokens.count == 4 else {
            throw ColorToolsError.invalidValue("rgb() 需要 3 或 4 个参数，实际为 \(tokens.count) 个")
        }
        let red = try parseRGBComponent(tokens[0], name: "red")
        let green = try parseRGBComponent(tokens[1], name: "green")
        let blue = try parseRGBComponent(tokens[2], name: "blue")
        let alpha = tokens.count == 4 ? try parseAlpha(tokens[3]) : 1
        return ColorValue(red: red, green: green, blue: blue, alpha: alpha)
    }

    private static func parseHSLFunction(_ text: String) throws -> ColorValue {
        let tokens = try functionArguments(text)
        guard tokens.count == 3 || tokens.count == 4 else {
            throw ColorToolsError.invalidValue("hsl() 需要 3 或 4 个参数，实际为 \(tokens.count) 个")
        }
        let hue = try parseAngle(tokens[0])
        let saturation = try parsePercentage(tokens[1], name: "saturation")
        let lightness = try parsePercentage(tokens[2], name: "lightness")
        let alpha = tokens.count == 4 ? try parseAlpha(tokens[3]) : 1
        return color(fromHSL: hue, saturation: saturation, lightness: lightness, alpha: alpha)
    }

    private static func parseHSVFunction(_ text: String) throws -> ColorValue {
        let tokens = try functionArguments(text)
        guard tokens.count == 3 || tokens.count == 4 else {
            throw ColorToolsError.invalidValue("hsv() 需要 3 或 4 个参数，实际为 \(tokens.count) 个")
        }
        let hue = try parseAngle(tokens[0])
        let saturation = try parsePercentage(tokens[1], name: "saturation")
        let value = try parsePercentage(tokens[2], name: "value")
        let alpha = tokens.count == 4 ? try parseAlpha(tokens[3]) : 1
        return color(fromHSV: hue, saturation: saturation, value: value, alpha: alpha)
    }

    private static func functionArguments(_ text: String) throws -> [String] {
        guard let open = text.firstIndex(of: "("), text.hasSuffix(")") else {
            throw ColorToolsError.unrecognizedFormat(text)
        }
        let inner = text[text.index(after: open)..<text.index(before: text.endIndex)]
        return inner
            .split(whereSeparator: { $0 == "," || $0 == "/" || $0.isWhitespace })
            .map(String.init)
    }

    private static func parseRGBComponent(_ token: String, name: String) throws -> Double {
        let text = token.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("%") {
            guard let value = Double(text.dropLast()), value.isFinite else {
                throw ColorToolsError.invalidValue("\(name) 不是有效数值：\(token)")
            }
            guard value >= 0, value <= 100 else {
                throw ColorToolsError.outOfRange("\(name) 超出范围 0%-100%：\(token)")
            }
            return value / 100 * 255
        }
        guard let value = Double(text), value.isFinite else {
            throw ColorToolsError.invalidValue("\(name) 不是有效数值：\(token)")
        }
        guard value >= 0, value <= 255 else {
            throw ColorToolsError.outOfRange("\(name) 超出范围 0-255：\(token)")
        }
        return value
    }

    /// CSS `<angle>` 单位及一单位对应的度数；`grad` 须排在 `rad` 之前，否则会被后者的后缀误匹配。
    private static let angleUnits: [(suffix: String, degrees: Double)] = [
        ("deg", 1), ("°", 1), ("grad", 0.9), ("rad", 180 / .pi), ("turn", 360),
    ]

    private static func parseAngle(_ token: String) throws -> Double {
        var text = token.trimmingCharacters(in: .whitespaces).lowercased()
        var degreesPerUnit = 1.0
        if let unit = angleUnits.first(where: { text.hasSuffix($0.suffix) }) {
            text.removeLast(unit.suffix.count)
            degreesPerUnit = unit.degrees
        }
        guard let value = Double(text), value.isFinite, (value * degreesPerUnit).isFinite else {
            throw ColorToolsError.invalidValue("hue 不是有效的角度：\(token)")
        }
        var wrapped = (value * degreesPerUnit).truncatingRemainder(dividingBy: 360)
        if wrapped < 0 { wrapped += 360 }
        return wrapped
    }

    private static func parsePercentage(_ token: String, name: String) throws -> Double {
        var text = token.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("%") { text.removeLast() }
        guard let value = Double(text), value.isFinite else {
            throw ColorToolsError.invalidValue("\(name) 不是有效数值：\(token)")
        }
        guard value >= 0, value <= 100 else {
            throw ColorToolsError.outOfRange("\(name) 超出范围 0%-100%：\(token)")
        }
        return value
    }

    private static func parseAlpha(_ token: String) throws -> Double {
        let text = token.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("%") {
            guard let value = Double(text.dropLast()), value.isFinite, value >= 0, value <= 100 else {
                throw ColorToolsError.outOfRange("alpha 超出范围 0%-100%：\(token)")
            }
            return value / 100
        }
        guard let value = Double(text), value.isFinite else {
            throw ColorToolsError.invalidValue("alpha 不是有效数值：\(token)")
        }
        guard value >= 0, value <= 1 else {
            throw ColorToolsError.outOfRange("alpha 超出范围 0-1：\(token)")
        }
        return value
    }

    // MARK: - 分量转换

    static func hsl(_ color: ColorValue) -> HSLComponents {
        let r = color.red / 255
        let g = color.green / 255
        let b = color.blue / 255
        let maxValue = max(r, g, b)
        let minValue = min(r, g, b)
        let delta = maxValue - minValue
        let lightness = (maxValue + minValue) / 2
        var hue = 0.0
        var saturation = 0.0
        if delta > 1e-12 {
            saturation = lightness > 0.5
                ? delta / (2 - maxValue - minValue)
                : delta / (maxValue + minValue)
            hue = hueDegrees(r: r, g: g, b: b, maxValue: maxValue, delta: delta)
        }
        return HSLComponents(
            hue: hue,
            saturation: min(max(saturation * 100, 0), 100),
            lightness: min(max(lightness * 100, 0), 100)
        )
    }

    static func hsv(_ color: ColorValue) -> HSVComponents {
        let r = color.red / 255
        let g = color.green / 255
        let b = color.blue / 255
        let maxValue = max(r, g, b)
        let minValue = min(r, g, b)
        let delta = maxValue - minValue
        let value = maxValue
        var hue = 0.0
        var saturation = 0.0
        if delta > 1e-12 {
            saturation = maxValue == 0 ? 0 : delta / maxValue
            hue = hueDegrees(r: r, g: g, b: b, maxValue: maxValue, delta: delta)
        }
        return HSVComponents(
            hue: hue,
            saturation: min(max(saturation * 100, 0), 100),
            value: min(max(value * 100, 0), 100)
        )
    }

    static func cmyk(_ color: ColorValue) -> CMYKComponents {
        let r = color.red / 255
        let g = color.green / 255
        let b = color.blue / 255
        let key = 1 - max(r, g, b)
        if key >= 1 - 1e-12 {
            return CMYKComponents(cyan: 0, magenta: 0, yellow: 0, key: 100)
        }
        let denominator = 1 - key
        let cyan = (1 - r - key) / denominator
        let magenta = (1 - g - key) / denominator
        let yellow = (1 - b - key) / denominator
        return CMYKComponents(
            cyan: min(max(cyan, 0), 1) * 100,
            magenta: min(max(magenta, 0), 1) * 100,
            yellow: min(max(yellow, 0), 1) * 100,
            key: min(max(key, 0), 1) * 100
        )
    }

    private static func hueDegrees(r: Double, g: Double, b: Double, maxValue: Double, delta: Double) -> Double {
        var hue: Double
        if maxValue == r {
            hue = (g - b) / delta + (g < b ? 6 : 0)
        } else if maxValue == g {
            hue = (b - r) / delta + 2
        } else {
            hue = (r - g) / delta + 4
        }
        hue *= 60
        if hue < 0 { hue += 360 }
        hue = hue.truncatingRemainder(dividingBy: 360)
        if hue < 0 { hue += 360 }
        return hue
    }

    // MARK: - 由分量构造

    static func color(fromHSL hue: Double, saturation: Double, lightness: Double, alpha: Double = 1) -> ColorValue {
        let normalized = normalizeHue(hue)
        let s = min(max(saturation, 0), 100) / 100
        let l = min(max(lightness, 0), 100) / 100
        let c = (1 - abs(2 * l - 1)) * s
        let hp = normalized / 60
        let x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1))
        let (r1, g1, b1) = rgbUnitPrimaries(hp: hp, c: c, x: x)
        let m = l - c / 2
        return ColorValue(
            red: (r1 + m) * 255,
            green: (g1 + m) * 255,
            blue: (b1 + m) * 255,
            alpha: alpha
        )
    }

    static func color(fromHSV hue: Double, saturation: Double, value: Double, alpha: Double = 1) -> ColorValue {
        let normalized = normalizeHue(hue)
        let s = min(max(saturation, 0), 100) / 100
        let v = min(max(value, 0), 100) / 100
        let c = v * s
        let hp = normalized / 60
        let x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1))
        let (r1, g1, b1) = rgbUnitPrimaries(hp: hp, c: c, x: x)
        let m = v - c
        return ColorValue(
            red: (r1 + m) * 255,
            green: (g1 + m) * 255,
            blue: (b1 + m) * 255,
            alpha: alpha
        )
    }

    private static func normalizeHue(_ hue: Double) -> Double {
        var wrapped = hue.truncatingRemainder(dividingBy: 360)
        if wrapped < 0 { wrapped += 360 }
        return wrapped
    }

    private static func rgbUnitPrimaries(hp: Double, c: Double, x: Double) -> (Double, Double, Double) {
        if hp < 1 { return (c, x, 0) }
        if hp < 2 { return (x, c, 0) }
        if hp < 3 { return (0, c, x) }
        if hp < 4 { return (0, x, c) }
        if hp < 5 { return (x, 0, c) }
        return (c, 0, x)
    }

    // MARK: - 文本输出

    static func hexString(_ color: ColorValue, includeAlpha: Bool = false) -> String {
        let r = UInt32(Int(color.red.rounded()))
        let g = UInt32(Int(color.green.rounded()))
        let b = UInt32(Int(color.blue.rounded()))
        if includeAlpha {
            let a = UInt32(Int((color.alpha * 255).rounded()))
            return String(format: "#%02X%02X%02X%02X", r, g, b, a)
        }
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    static func rgbString(_ color: ColorValue) -> String {
        "rgb(\(Int(color.red.rounded())), \(Int(color.green.rounded())), \(Int(color.blue.rounded())))"
    }

    static func rgbaString(_ color: ColorValue) -> String {
        let alpha = formatNumber(color.alpha, decimals: 3)
        return "rgba(\(Int(color.red.rounded())), \(Int(color.green.rounded())), \(Int(color.blue.rounded())), \(alpha))"
    }

    static func hslString(_ color: ColorValue) -> String {
        let components = hsl(color)
        let h = formatNumber(components.hue, decimals: 1)
        let s = formatNumber(components.saturation, decimals: 1)
        let l = formatNumber(components.lightness, decimals: 1)
        return "hsl(\(h), \(s)%, \(l)%)"
    }

    static func hsvString(_ color: ColorValue) -> String {
        let components = hsv(color)
        let h = formatNumber(components.hue, decimals: 1)
        let s = formatNumber(components.saturation, decimals: 1)
        let v = formatNumber(components.value, decimals: 1)
        return "hsv(\(h), \(s)%, \(v)%)"
    }

    static func cmykString(_ color: ColorValue) -> String {
        let components = cmyk(color)
        let c = formatNumber(components.cyan, decimals: 1)
        let m = formatNumber(components.magenta, decimals: 1)
        let y = formatNumber(components.yellow, decimals: 1)
        let k = formatNumber(components.key, decimals: 1)
        return "cmyk(\(c)%, \(m)%, \(y)%, \(k)%)"
    }

    static func describe(_ color: ColorValue) -> ColorDescriptions {
        let opaqueHex = hexString(color, includeAlpha: false)
        let alphaHex = hexString(color, includeAlpha: true)
        return ColorDescriptions(
            hex: color.alpha < 1 ? alphaHex : opaqueHex,
            hexWithAlpha: alphaHex,
            rgb: rgbString(color),
            rgba: rgbaString(color),
            hsl: hslString(color),
            hsv: hsvString(color),
            cmyk: cmykString(color)
        )
    }

    private static func formatNumber(_ value: Double, decimals: Int) -> String {
        let factor = pow(10.0, Double(decimals))
        let rounded = (value * factor).rounded() / factor
        if rounded == 0 { return "0" }
        let text = String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), rounded)
        guard text.contains(".") else { return text }
        var result = text
        while result.hasSuffix("0") { result.removeLast() }
        if result.hasSuffix(".") { result.removeLast() }
        return result
    }
}
