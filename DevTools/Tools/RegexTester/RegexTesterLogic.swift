import Foundation

/// 正则表达式编译选项（对应 NSRegularExpression.Options 的四个常用开关）。
struct RegexTesterOptions: Equatable {
    var ignoreCase = false
    var multiline = false
    var dotMatchesLineSeparators = false
    var allowCommentsAndWhitespace = false

    var nsOptions: NSRegularExpression.Options {
        var options: NSRegularExpression.Options = []
        if ignoreCase { options.insert(.caseInsensitive) }
        if multiline { options.insert(.anchorsMatchLines) }
        if dotMatchesLineSeparators { options.insert(.dotMatchesLineSeparators) }
        if allowCommentsAndWhitespace { options.insert(.allowCommentsAndWhitespace) }
        return options
    }
}

/// 单个捕获组（index 从 1 开始）。未参与匹配的组 range/text 为 nil。
struct RegexCaptureGroup: Equatable {
    let index: Int
    let range: NSRange?
    let text: String?

    var isMatched: Bool { range != nil && text != nil }
}

/// 单个匹配项。range 为 UTF-16 偏移（与 NSRegularExpression 一致）。
struct RegexMatchItem: Equatable {
    let index: Int
    let range: NSRange
    let text: String
    let groups: [RegexCaptureGroup]

    var matchedGroups: [RegexCaptureGroup] {
        groups.filter(\.isMatched)
    }
}

struct RegexTestResult: Equatable {
    let matches: [RegexMatchItem]
    let replaced: String

    var matchCount: Int { matches.count }
    var isMatch: Bool { !matches.isEmpty }
}

enum RegexTesterError: LocalizedError, Equatable {
    case invalidPattern(message: String)

    var errorDescription: String? {
        switch self {
        case .invalidPattern(let message):
            return "无效的正则表达式：\(message)"
        }
    }
}

/// 纯逻辑：编译正则、收集全部匹配与捕获组、按模板替换。
enum RegexTesterLogic {

    // MARK: - 编译

    static func compile(pattern: String, options: RegexTesterOptions = RegexTesterOptions()) throws -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: options.nsOptions)
        } catch {
            let message = (error as NSError).localizedDescription
            throw RegexTesterError.invalidPattern(message: message)
        }
    }

    // MARK: - 匹配

    /// 返回全部匹配项（不含仅零宽的特殊过滤）以及按 replacementTemplate 替换后的文本。
    static func test(
        pattern: String,
        text: String,
        options: RegexTesterOptions = RegexTesterOptions(),
        replacementTemplate: String = ""
    ) throws -> RegexTestResult {
        let regex = try compile(pattern: pattern, options: options)
        let matches = try collectMatches(regex: regex, text: text)
        let replaced = replace(compiled: regex, text: text, template: replacementTemplate)
        return RegexTestResult(matches: matches, replaced: replaced)
    }

    /// 只返回匹配项。
    static func matches(
        pattern: String,
        text: String,
        options: RegexTesterOptions = RegexTesterOptions()
    ) throws -> [RegexMatchItem] {
        let regex = try compile(pattern: pattern, options: options)
        return try collectMatches(regex: regex, text: text)
    }

    private static func collectMatches(regex: NSRegularExpression, text: String) throws -> [RegexMatchItem] {
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        let rawMatches = regex.matches(in: text, options: [], range: fullRange)
        var items: [RegexMatchItem] = []
        items.reserveCapacity(rawMatches.count)

        for (index, match) in rawMatches.enumerated() {
            let full = match.range
            let matchedText = substring(in: text, range: full) ?? ""
            var groups: [RegexCaptureGroup] = []
            if match.numberOfRanges > 1 {
                for groupIndex in 1..<match.numberOfRanges {
                    let range = match.range(at: groupIndex)
                    if range.location == NSNotFound || range.length < 0 {
                        groups.append(RegexCaptureGroup(index: groupIndex, range: nil, text: nil))
                    } else {
                        let groupText = substring(in: text, range: range)
                        groups.append(RegexCaptureGroup(index: groupIndex, range: range, text: groupText))
                    }
                }
            }
            items.append(RegexMatchItem(index: index, range: full, text: matchedText, groups: groups))
        }
        return items
    }

    // MARK: - 匹配报告

    /// 报告默认最多列出的匹配数。
    static let maxReportedMatches = 200

    /// 把匹配项写成可读文本，每个匹配一行、其捕获组缩进列在下方；超过 `limit` 时截断并注明总数。
    static func report(for matches: [RegexMatchItem], limit: Int = maxReportedMatches) -> String {
        var lines: [String] = []
        for match in matches.prefix(limit) {
            lines.append("#\(match.index + 1)  位置 \(match.range.location) 长度 \(match.range.length)  \"\(escape(match.text))\"")
            for group in match.groups {
                if let text = group.text, let range = group.range {
                    lines.append("    捕获组 \(group.index): \"\(escape(text))\"  位置 \(range.location) 长度 \(range.length)")
                } else {
                    lines.append("    捕获组 \(group.index): 未匹配")
                }
            }
        }
        if matches.count > limit {
            lines.append("…… 共 \(matches.count) 个匹配，仅显示前 \(limit) 个")
        }
        return lines.joined(separator: "\n")
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }

    // MARK: - 替换

    /// 按模板替换全部匹配（模板语法同 NSRegularExpression：$0 为整段匹配，$1 为第一个捕获组）。
    static func replace(
        pattern: String,
        text: String,
        options: RegexTesterOptions = RegexTesterOptions(),
        template: String
    ) throws -> String {
        let regex = try compile(pattern: pattern, options: options)
        return replace(compiled: regex, text: text, template: template)
    }

    private static func replace(compiled regex: NSRegularExpression, text: String, template: String) -> String {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    // MARK: - 工具

    /// 安全地把 NSRange 转回 Swift String 子串；越界或 NSNotFound 返回 nil，绝不崩溃。
    static func substring(in text: String, range: NSRange) -> String? {
        guard range.location != NSNotFound, range.location >= 0, range.length >= 0 else { return nil }
        guard range.location + range.length <= (text as NSString).length else { return nil }
        guard let swiftRange = Range(range, in: text) else { return nil }
        return String(text[swiftRange])
    }
}
