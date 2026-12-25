import Foundation

/// 依次给出 HTML / SVG 源码里真正的开始标签，跳过注释、声明和脚本等元素里的文字。
/// 遇到没写完的标签就停止，不报错；需要完整校验时用 `MarkupTokenizer`。
struct MarkupTagScanner {

    struct Tag {
        /// 小写标签名。
        let name: String
        let range: Range<Int>
        let isSelfClosing: Bool
        /// 属性名为小写；没有写值的属性，值为空。
        let attributes: [(name: String, value: String)]

        func attribute(_ name: String) -> String? { attributes.first { $0.name == name }?.value }
    }

    private static let rawElements: Set<String> = ["script", "style", "textarea", "title"]

    private let bytes: [UInt8]
    private let isHTML: Bool
    private var position = 0

    init(_ bytes: [UInt8], isHTML: Bool) {
        self.bytes = bytes
        self.isHTML = isHTML
    }

    mutating func next() -> Tag? {
        while let start = bytes[position...].firstIndex(of: UInt8(ascii: "<")), start + 1 < bytes.count {
            position = start + 1
            switch bytes[start + 1] {
            case UInt8(ascii: "!"):
                skipDeclaration(from: start)
            case UInt8(ascii: "?"):
                position = FormatterText.find(">", in: bytes, from: start) ?? bytes.count
            case let letter where letter.isASCIILetter:
                guard let tag = scanTag(from: start) else {
                    position = bytes.count
                    return nil
                }
                position = tag.range.upperBound
                if isHTML, MarkupTagScanner.rawElements.contains(tag.name) { skipRawText(of: tag.name) }
                return tag
            default:
                break
            }
        }
        position = bytes.count
        return nil
    }

    /// `<!DOCTYPE …>` 结束后的位置；源码不以它开头则返回 nil。
    static func doctypeEnd(_ bytes: [UInt8]) -> Int? {
        guard bytes.prefix(9).map(\.asciiLowercased) == Array("<!doctype".utf8) else { return nil }
        var scanner = MarkupTagScanner(bytes, isHTML: true)
        scanner.skipDeclaration(from: 0)
        return scanner.position
    }

    private mutating func skipDeclaration(from start: Int) {
        if bytes[start...].starts(with: "<!--".utf8) {
            position = FormatterText.find("-->", in: bytes, from: start + (isHTML ? 2 : 4)).map { $0 + 3 } ?? bytes.count
            return
        }
        if bytes[start...].starts(with: "<![CDATA[".utf8) {
            position = FormatterText.find("]]>", in: bytes, from: start).map { $0 + 3 } ?? bytes.count
            return
        }
        // DOCTYPE 的内部子集 `[...]` 里还有别的声明。
        var isInSubset = false
        while position < bytes.count {
            switch bytes[position] {
            case UInt8(ascii: "[") where !isHTML: isInSubset = true
            case UInt8(ascii: "]"): isInSubset = false
            case UInt8(ascii: ">") where !isInSubset:
                position += 1
                return
            default: break
            }
            position += 1
        }
    }

    private mutating func skipRawText(of name: String) {
        while let close = FormatterText.find("</", in: bytes, from: position) {
            position = close + 2
            if bytes[position...].prefix(name.utf8.count).map(\.asciiLowercased) == Array(name.utf8) { return }
        }
        position = bytes.count
    }

    private func scanTag(from start: Int) -> Tag? {
        var index = start + 1
        func skip(while condition: (UInt8) -> Bool) -> Range<Int> {
            let lower = index
            while index < bytes.count, condition(bytes[index]) { index += 1 }
            return lower..<index
        }
        func lowercased(_ range: Range<Int>) -> String {
            String(decoding: bytes[range].lazy.map(\.asciiLowercased), as: UTF8.self)
        }
        let slash = UInt8(ascii: "/"), end = UInt8(ascii: ">"), equals = UInt8(ascii: "=")
        let name = lowercased(skip { !$0.isMarkupSpace && $0 != end && $0 != slash })
        var attributes: [(name: String, value: String)] = []
        while true {
            _ = skip { $0.isMarkupSpace || $0 == slash }
            guard index < bytes.count else { return nil }
            if bytes[index] == end {
                return Tag(name: name, range: start..<(index + 1), isSelfClosing: bytes[index - 1] == slash, attributes: attributes)
            }
            let first = index
            index += 1
            _ = skip { !$0.isMarkupSpace && $0 != end && $0 != slash && $0 != equals }
            let attributeName = lowercased(first..<index)
            _ = skip { $0.isMarkupSpace }
            var value = index..<index
            if index < bytes.count, bytes[index] == equals {
                index += 1
                _ = skip { $0.isMarkupSpace }
                if index < bytes.count, bytes[index] == UInt8(ascii: "\"") || bytes[index] == UInt8(ascii: "'") {
                    let quote = bytes[index]
                    index += 1
                    value = skip { $0 != quote }
                    index += 1
                } else {
                    value = skip { !$0.isMarkupSpace && $0 != end }
                }
            }
            attributes.append((attributeName, String(decoding: bytes[value], as: UTF8.self)))
        }
    }
}
