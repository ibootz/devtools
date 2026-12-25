import Foundation

/// 缩进风格选项：2 空格 / 4 空格 / Tab。
enum FormatterIndent: String, CaseIterable, Identifiable, Sendable {
    case twoSpaces
    case fourSpaces
    case tab

    var id: String { rawValue }

    var title: String {
        switch self {
        case .twoSpaces: return "2 空格"
        case .fourSpaces: return "4 空格"
        case .tab: return "Tab"
        }
    }

    /// 单层缩进对应的字符串。
    var unit: String {
        switch self {
        case .twoSpaces: return "  "
        case .fourSpaces: return "    "
        case .tab: return "\t"
        }
    }
}

/// 各格式化工具共用的选项。
struct FormatterOptions: Equatable, Sendable {
    var indent: FormatterIndent

    init(indent: FormatterIndent = .twoSpaces) {
        self.indent = indent
    }
}

/// 格式化错误：空输入或源码不合法。
enum FormatterError: LocalizedError, Equatable {
    case emptyInput
    case malformed(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "输入为空"
        case .malformed(let message):
            return "格式有误：\(message)"
        }
    }
}

/// 多个 formatter 共用的文本工具函数。
enum FormatterText {
    /// 输入去掉首尾空白后为空则抛错。
    static func requireNonEmpty(_ input: String) throws {
        let whitespace = CharacterSet.whitespacesAndNewlines
        if input.unicodeScalars.allSatisfy({ whitespace.contains($0) }) {
            throw FormatterError.emptyInput
        }
    }

    /// 词法分析按 UTF-8 字节进行：各语言的语法字符都是 ASCII，
    /// 而按 Character 切分会把引号与其后的组合字符、`\r\n` 并成一个。
    static func bytes(_ input: String) -> [UInt8] {
        var contiguous = input
        return contiguous.withUTF8 { Array($0) }
    }

    /// 去掉首尾的标记空白（见 `UInt8.isMarkupSpace`）。
    static func trimmed(_ slice: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        guard let first = slice.firstIndex(where: { !$0.isMarkupSpace }),
              let last = slice.lastIndex(where: { !$0.isMarkupSpace }) else { return slice.prefix(0) }
        return slice[first...last]
    }

    /// `target` 在 `start` 之后（且完整位于 `end` 之前）首次出现的位置。
    static func find(_ target: StaticString, in bytes: [UInt8], from start: Int, to end: Int? = nil) -> Int? {
        let length = target.utf8CodeUnitCount
        let end = end ?? bytes.count
        guard start >= 0, start + length <= end else { return nil }
        return bytes.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress,
                  let hit = memmem(base + start, end - start, target.utf8Start, length) else { return nil }
            return UnsafeRawPointer(base).distance(to: UnsafeRawPointer(hit))
        }
    }
}

extension UInt8 {
    /// HTML / XML / CSS 定义的空白：空格、Tab、换行、换页、回车。不含不换行空格与全角空格，它们是正文内容。
    var isMarkupSpace: Bool { self == 0x20 || (self >= 0x09 && self <= 0x0D && self != 0x0B) }

    var isLineBreak: Bool { self == 0x0A || self == 0x0D }

    var isASCIIDigit: Bool { self >= 0x30 && self <= 0x39 }

    var isASCIILetter: Bool { (self | 0x20) >= 0x61 && (self | 0x20) <= 0x7A }

    /// 非 ASCII 字节一律视为标识符的一部分。
    var isIdentifierPart: Bool {
        isASCIILetter || isASCIIDigit || self == UInt8(ascii: "_") || self == UInt8(ascii: "$") || self >= 0x80
    }

    var asciiLowercased: UInt8 { self >= 0x41 && self <= 0x5A ? self | 0x20 : self }
}

/// 带缩进的输出缓冲区，供按 token 打印的格式化器使用。
struct FormatterOutput {
    private(set) var bytes: [UInt8] = []
    private(set) var atLineStart = true
    var indent = 0
    private let unit: [UInt8]
    /// 再深的嵌套不继续缩进。没有上限时，几万个未闭合标签就能让输出膨胀到数 GB。
    private static let maxIndent = 256

    init(unit: String, capacity: Int) {
        self.unit = Array(unit.utf8)
        bytes.reserveCapacity(capacity)
    }

    var last: UInt8? { bytes.last }

    mutating func trimTrailingSpaces() {
        while bytes.last == 0x20 { bytes.removeLast() }
    }

    mutating func ensureSpace() {
        guard !atLineStart, let last = bytes.last, last != 0x20, last != 0x0A else { return }
        bytes.append(0x20)
    }

    private mutating func beginLine() {
        guard atLineStart else { return }
        for _ in 0..<min(max(0, indent), FormatterOutput.maxIndent) { bytes.append(contentsOf: unit) }
        atLineStart = false
    }

    mutating func write(_ slice: ArraySlice<UInt8>) {
        beginLine()
        bytes.append(contentsOf: slice)
    }

    mutating func write(text: String) {
        beginLine()
        bytes.append(contentsOf: text.utf8)
    }

    mutating func write(_ text: StaticString) {
        beginLine()
        bytes.append(contentsOf: UnsafeBufferPointer(start: text.utf8Start, count: text.utf8CodeUnitCount))
    }

    /// 写入正文，连续的标记空白折叠成一个空格。前面已经以空格结尾时不再重复。
    mutating func writeCollapsed(_ slice: ArraySlice<UInt8>) {
        beginLine()
        for byte in slice {
            if byte.isMarkupSpace {
                if bytes.last != 0x20 { bytes.append(0x20) }
            } else {
                bytes.append(byte)
            }
        }
    }

    mutating func newline() {
        trimTrailingSpaces()
        if let last = bytes.last, last != 0x0A { bytes.append(0x0A) }
        atLineStart = true
    }

    /// 去掉结尾的空格与换行后返回文本。
    mutating func finish() -> String {
        while let last = bytes.last, last == 0x20 || last == 0x0A { bytes.removeLast() }
        return String(decoding: bytes, as: UTF8.self)
    }
}
