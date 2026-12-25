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
    /// 匹配超过时限被中止，多为嵌套量词引起的灾难性回溯。
    case timedOut(seconds: TimeInterval)
    /// 正则引擎中途放弃（回溯栈超出上限），结果不完整。
    case matchingFailed

    var errorDescription: String? {
        switch self {
        case .invalidPattern(let message):
            return "无效的正则表达式：\(message)"
        case .timedOut(let seconds):
            return "匹配超过 \(seconds.formatted()) 秒，已中止：请简化嵌套量词（例如把 (a+)+ 改成 a+）或缩短文本"
        case .matchingFailed:
            return "匹配所需的回溯超出正则引擎上限，已中止：请简化重复分组（例如把 (a|b)+ 改成 [ab]+）或缩短文本"
        }
    }
}

/// 纯逻辑：编译正则、收集全部匹配与捕获组、按模板替换。
enum RegexTesterLogic {

    /// 单次匹配的默认时限（秒）。
    static let defaultTimeLimit: TimeInterval = 2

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
        replacementTemplate: String = "",
        timeLimit: TimeInterval = defaultTimeLimit
    ) throws -> RegexTestResult {
        let regex = try compile(pattern: pattern, options: options)
        let results = try rawMatches(regex: regex, text: text, timeLimit: timeLimit)
        return RegexTestResult(
            matches: items(from: results, text: text),
            replaced: replace(results, regex: regex, text: text, template: replacementTemplate)
        )
    }

    /// 只返回匹配项。
    static func matches(
        pattern: String,
        text: String,
        options: RegexTesterOptions = RegexTesterOptions(),
        timeLimit: TimeInterval = defaultTimeLimit
    ) throws -> [RegexMatchItem] {
        let regex = try compile(pattern: pattern, options: options)
        return items(from: try rawMatches(regex: regex, text: text, timeLimit: timeLimit), text: text)
    }

    /// 引擎超时或回溯栈溢出时抛错；`NSRegularExpression.matches` 在这两种情况下分别会卡死、静默返回空数组。
    private static func rawMatches(
        regex: NSRegularExpression,
        text: String,
        timeLimit: TimeInterval
    ) throws -> [NSTextCheckingResult] {
        let deadline = ProcessInfo.processInfo.systemUptime + timeLimit
        var results: [NSTextCheckingResult] = []
        var failure: RegexTesterError?
        let range = NSRange(location: 0, length: text.utf16.count)
        regex.enumerateMatches(in: text, options: [.reportProgress, .reportCompletion], range: range) { match, flags, stop in
            if let match { results.append(match) }
            if flags.contains(.internalError) {
                failure = .matchingFailed
            } else if flags.contains(.progress), ProcessInfo.processInfo.systemUptime > deadline {
                failure = .timedOut(seconds: timeLimit)
                stop.pointee = true
            }
        }
        if let failure { throw failure }
        return results
    }

    private static func items(from rawMatches: [NSTextCheckingResult], text: String) -> [RegexMatchItem] {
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
        template: String,
        timeLimit: TimeInterval = defaultTimeLimit
    ) throws -> String {
        let regex = try compile(pattern: pattern, options: options)
        let results = try rawMatches(regex: regex, text: text, timeLimit: timeLimit)
        return replace(results, regex: regex, text: text, template: template)
    }

    /// 用已有的匹配结果拼出替换后的文本，不重新匹配。
    private static func replace(
        _ results: [NSTextCheckingResult],
        regex: NSRegularExpression,
        text: String,
        template: String
    ) -> String {
        guard !results.isEmpty else { return text }
        let source = text as NSString
        let output = NSMutableString()
        var position = 0
        for result in results {
            output.append(source.substring(with: NSRange(location: position, length: result.range.location - position)))
            output.append(regex.replacementString(for: result, in: text, offset: 0, template: template))
            position = result.range.location + result.range.length
        }
        output.append(source.substring(from: position))
        return output as String
    }

    // MARK: - 工具

    /// 安全地把 NSRange 转回 Swift String 子串；越界或 NSNotFound 返回 nil，绝不崩溃。
    static func substring(in text: String, range: NSRange) -> String? {
        guard range.location != NSNotFound, range.location >= 0, range.length >= 0 else { return nil }
        let length = text.utf16.count
        guard range.location <= length, range.length <= length - range.location else { return nil }
        guard let swiftRange = Range(range, in: text) else { return nil }
        return String(text[swiftRange])
    }
}
