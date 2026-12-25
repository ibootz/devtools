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
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw FormatterError.emptyInput
        }
    }

    /// 把任意连续空白（空格、Tab、换行）折叠成单个空格；保留首尾各一个空格。
    static func collapseWhitespaceRuns(_ text: String) -> String {
        var result = ""
        var inWhitespace = false
        for ch in text {
            if ch.isWhitespace {
                if !inWhitespace {
                    result.append(" ")
                    inWhitespace = true
                }
            } else {
                result.append(ch)
                inWhitespace = false
            }
        }
        return result
    }

    /// 把任意连续空白折叠成单个空格并去掉首尾空白。
    static func collapseAndTrim(_ text: String) -> String {
        collapseWhitespaceRuns(text).trimmingCharacters(in: .whitespaces)
    }
}
