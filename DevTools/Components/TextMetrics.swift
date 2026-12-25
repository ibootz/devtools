import Foundation

/// 文本的规模统计，供面板标题与行号使用。
enum TextMetrics {
    /// 超过此字节数不再逐个数字符（字素切分较慢），改为显示体积。
    private static let exactCountLimit = 100_000

    /// 例如「12 字符 · 1 行」，大文本为「1.2 MB · 30,000 行」；空文本返回 nil。
    static func summary(of text: String) -> String? {
        guard !text.isEmpty else { return nil }
        let bytes = text.utf8.count
        let size = bytes <= exactCountLimit
            ? "\(text.count.formatted()) 字符"
            : Int64(bytes).formatted(.byteCount(style: .file))
        return "\(size) · \(lineCount(of: text).formatted()) 行"
    }

    static func lineCount(of text: String) -> Int {
        var count = 1
        var previous: UInt8 = 0
        for byte in text.utf8 {
            // CRLF 算一次换行。
            if byte == 0x0D || (byte == 0x0A && previous != 0x0D) { count += 1 }
            previous = byte
        }
        return count
    }

    /// 每个逻辑行起点的 UTF-16 偏移，至少含 0。
    static func lineStarts(of text: String) -> [Int] {
        var starts = [0]
        var offset = 0
        var previous: UInt16 = 0
        for unit in text.utf16 {
            offset += 1
            if unit == 0x0A, previous == 0x0D {
                starts[starts.count - 1] = offset
            } else if unit == 0x0A || unit == 0x0D {
                starts.append(offset)
            }
            previous = unit
        }
        return starts
    }
}
