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

    /// 校验输入是否为 SVG，并去掉首尾空白与 XML 声明。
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
        guard text.range(of: "<svg", options: .caseInsensitive) != nil else {
            throw SVGToCSSError.invalidSVG("未找到 <svg> 标签。")
        }
        let hasClosing = text.range(of: "</svg>", options: .caseInsensitive) != nil
        if !hasClosing {
            let selfClosed = text.range(of: #"<svg\b[^>]*/>"#, options: [.regularExpression, .caseInsensitive]) != nil
            if !selfClosed {
                throw SVGToCSSError.invalidSVG("缺少 </svg> 闭合标签。")
            }
        }
        return text
    }

    // MARK: - 编码

    /// 生成可安全放入 CSS `url("...")` 的 SVG URL 编码文本。
    static func urlEncode(_ svg: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~!$&'()*+,;=:@/?[]")
        var out = ""
        for scalar in svg.unicodeScalars {
            if allowed.contains(scalar) {
                out.unicodeScalars.append(scalar)
            } else {
                for byte in String(scalar).utf8 {
                    out += String(format: "%%%02X", byte)
                }
            }
        }
        return out
    }

    // MARK: - 尺寸提取

    /// 从 `viewBox` 提取宽高；没有 viewBox 时退回 `width` / `height` 属性。
    static func viewBoxSize(_ svg: String) -> (width: Double, height: Double)? {
        if let match = firstCapture(pattern: #"viewBox\s*=\s*["']([^"']*)["']"#, in: svg) {
            let parts = match
                .split(whereSeparator: { $0.isWhitespace || $0 == "," })
                .compactMap { Double($0) }
            if parts.count >= 4 {
                let width = parts[2]
                let height = parts[3]
                if width > 0, height > 0 {
                    return (width, height)
                }
            }
        }
        let width = lengthAttribute("width", in: svg)
        let height = lengthAttribute("height", in: svg)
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

    private static func lengthAttribute(_ name: String, in svg: String) -> Double? {
        let pattern = "(?<![-a-zA-Z0-9])" + name + #"\s*=\s*["']\s*([0-9]+(?:\.[0-9]+)?)\s*(?:px)?\s*["']"#
        guard let raw = firstCapture(pattern: pattern, in: svg) else { return nil }
        return Double(raw)
    }

    private static func firstCapture(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1,
              let captured = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[captured])
    }
}
