import Foundation

/// SVG 转 CSS 的选项。
struct SVGToCSSOptions: Equatable {
    /// data URI 的编码方式。
    enum Encoding: String, CaseIterable, Identifiable {
        case urlEncoded
        case base64

        var id: String { rawValue }

        var title: String {
            switch self {
            case .urlEncoded: return "URL 编码"
            case .base64: return "Base64"
            }
        }
    }

    var encoding: Encoding
    var includeBackgroundRepeat: Bool
    var includeBackgroundSize: Bool
    /// 非空时把声明包进该选择器（如 `.icon { ... }`）。
    var selector: String

    init(encoding: Encoding = .urlEncoded,
         includeBackgroundRepeat: Bool = true,
         includeBackgroundSize: Bool = true,
         selector: String = "") {
        self.encoding = encoding
        self.includeBackgroundRepeat = includeBackgroundRepeat
        self.includeBackgroundSize = includeBackgroundSize
        self.selector = selector
    }
}

/// SVG 转 CSS 时可能抛出的错误。
enum SVGToCSSError: LocalizedError, Equatable {
    case emptyInput
    case invalidSVG(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "输入为空，请提供 SVG 代码。"
        case .invalidSVG(let detail):
            return "无效的 SVG：\(detail)"
        }
    }
}

enum SVGToCSSLogic {

    /// 把 SVG 源码转换成 CSS `background-image` 声明（可选包进选择器）。
    static func convert(_ svg: String, options: SVGToCSSOptions = SVGToCSSOptions()) throws -> String {
        let normalized = try normalize(svg)

        let dataURI: String
        switch options.encoding {
        case .urlEncoded:
            dataURI = "data:image/svg+xml,\(urlEncode(normalized))"
        case .base64:
            dataURI = "data:image/svg+xml;base64,\(Data(normalized.utf8).base64EncodedString())"
        }

        var declarations: [String] = ["background-image: url(\"\(dataURI)\");"]
        if options.includeBackgroundRepeat {
            declarations.append("background-repeat: no-repeat;")
        }
        if options.includeBackgroundSize, let size = viewBoxSize(normalized) {
            declarations.append("background-size: \(formatNumber(size.width))px \(formatNumber(size.height))px;")
        }

        let selector = options.selector.trimmingCharacters(in: .whitespacesAndNewlines)
        if selector.isEmpty {
            return declarations.joined(separator: "\n")
        }
        let body = declarations.map { "  " + $0 }.joined(separator: "\n")
        return "\(selector) {\n\(body)\n}"
    }

    // MARK: - 输入归一化与校验

    /// 校验输入是否为 SVG，去掉首尾空白与 XML 声明，并补上缺少的命名空间。
    static func normalize(_ svg: String) throws -> String {
        var text = svg.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw SVGToCSSError.emptyInput
        }
        if text.hasPrefix("<?xml") || text.hasPrefix("<?XML") {
            if let range = text.range(of: "?>") {
                text = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        guard let root = rootTag(text) else {
            throw SVGToCSSError.invalidSVG("未找到 <svg> 标签。")
        }
        if !root.isSelfClosing, text.range(of: "</svg", options: .caseInsensitive) == nil {
            throw SVGToCSSError.invalidSVG("缺少 </svg> 闭合标签。")
        }
        return addingNamespaces(to: text, root: root)
    }

    /// 内嵌在网页里的 SVG 可以不写命名空间，作为图片加载时缺了就不显示。
    private static func addingNamespaces(to svg: String, root: MarkupTagScanner.Tag) -> String {
        var declarations = ""
        if root.attribute("xmlns") == nil {
            declarations += " xmlns=\"http://www.w3.org/2000/svg\""
        }
        if root.attribute("xmlns:xlink") == nil, svg.contains("xlink:") {
            declarations += " xmlns:xlink=\"http://www.w3.org/1999/xlink\""
        }
        guard !declarations.isEmpty else { return svg }
        let bytes = FormatterText.bytes(svg)
        let position = root.range.lowerBound + "<svg".utf8.count
        return String(decoding: bytes[..<position], as: UTF8.self) + declarations + String(decoding: bytes[position...], as: UTF8.self)
    }

    private static func rootTag(_ svg: String) -> MarkupTagScanner.Tag? {
        var scanner = MarkupTagScanner(FormatterText.bytes(svg), isHTML: false)
        while let tag = scanner.next() {
            if tag.name == "svg" { return tag }
        }
        return nil
    }

    // MARK: - 编码

    /// 生成可安全放入 CSS `url("...")` 的 SVG URL 编码文本。
    static func urlEncode(_ svg: String) -> String {
        let hex = Array("0123456789ABCDEF".utf8)
        var out: [UInt8] = []
        out.reserveCapacity(svg.utf8.count * 3 / 2)
        for byte in svg.utf8 {
            if isURLSafe(byte) {
                out.append(byte)
            } else {
                out.append(UInt8(ascii: "%"))
                out.append(hex[Int(byte >> 4)])
                out.append(hex[Int(byte & 0x0F)])
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func isURLSafe(_ byte: UInt8) -> Bool {
        if byte.isASCIILetter || byte.isASCIIDigit { return true }
        switch byte {
        case UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"), UInt8(ascii: "!"), UInt8(ascii: "$"),
             UInt8(ascii: "&"), UInt8(ascii: "'"), UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: "*"), UInt8(ascii: "+"),
             UInt8(ascii: ","), UInt8(ascii: ";"), UInt8(ascii: "="), UInt8(ascii: ":"), UInt8(ascii: "@"), UInt8(ascii: "/"),
             UInt8(ascii: "?"), UInt8(ascii: "["), UInt8(ascii: "]"):
            return true
        default:
            return false
        }
    }

    // MARK: - 尺寸提取

    /// 从 `<svg>` 的 `viewBox` 提取宽高；没有 viewBox 时退回它的 `width` / `height` 属性。
    static func viewBoxSize(_ svg: String) -> (width: Double, height: Double)? {
        guard let root = rootTag(svg) else { return nil }
        if let viewBox = root.attribute("viewbox") {
            let parts = viewBox
                .split(whereSeparator: { $0.isWhitespace || $0 == "," })
                .compactMap { Double($0) }
            if parts.count >= 4 {
                let width = parts[2]
                let height = parts[3]
                if width > 0, height > 0, width.isFinite, height.isFinite {
                    return (width, height)
                }
            }
        }
        let width = root.attribute("width").flatMap(pixelLength)
        let height = root.attribute("height").flatMap(pixelLength)
        if let width, let height, width > 0, height > 0 {
            return (width, height)
        }
        return nil
    }

    static func formatNumber(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 {
            return String(Int64(value))
        }
        return String(value)
    }

    /// 只认纯数字与 `px`，其余单位（如 `%`、`em`）换算不出像素。
    private static func pixelLength(_ value: String) -> Double? {
        var digits = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.lowercased().hasSuffix("px") { digits = digits.dropLast(2).trimmingCharacters(in: .whitespaces) }
        guard digits.utf8.allSatisfy({ $0.isASCIIDigit || $0 == UInt8(ascii: ".") }) else { return nil }
        return Double(digits)
    }
}
