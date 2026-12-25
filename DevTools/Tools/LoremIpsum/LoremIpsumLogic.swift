import Foundation

/// 自实现的确定性伪随机数生成器（SplitMix64），用于固定 seed 复现结果。
struct LoremIpsumRNG: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum LoremUnit: String, CaseIterable, Identifiable {
    case paragraphs
    case sentences
    case words
    case emails
    case names

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paragraphs: return "段落"
        case .sentences: return "句子"
        case .words: return "单词"
        case .emails: return "邮箱"
        case .names: return "人名"
        }
    }

    var supportsLoremPrefix: Bool {
        switch self {
        case .paragraphs, .sentences, .words: return true
        case .emails, .names: return false
        }
    }
}

struct LoremOptions: Equatable {
    var kind: LoremUnit = .paragraphs
    var count: Int = 3
    var startWithLoremIpsum: Bool = true
    /// 为 nil 时每次生成取新的随机种子。
    var seed: UInt64? = nil
}

enum LoremIpsumError: LocalizedError, Equatable {
    case invalidCount(count: Int, allowed: ClosedRange<Int>)

    var errorDescription: String? {
        switch self {
        case .invalidCount(let count, let allowed):
            return "数量 \(count) 超出范围，有效范围为 \(allowed.lowerBound)～\(allowed.upperBound)"
        }
    }
}

/// 纯逻辑：内置 Lorem Ipsum 词库，按固定 seed 确定性生成段落 / 句子 / 单词 / 邮箱 / 人名。
enum LoremIpsumLogic {

    static let minCount = 1
    static let maxCount = 1000
    static let countRange = minCount...maxCount

    static let openingWords = ["Lorem", "ipsum", "dolor", "sit", "amet"]
    static let firstSentence = "Lorem ipsum dolor sit amet, consectetur adipiscing elit."
    static let openingPrefix = "Lorem ipsum"

    /// 内置拉丁占位词库（全部小写、无标点、无重复）。
    static let latinWords: [String] = [
        "lorem", "ipsum", "dolor", "sit", "amet", "consectetur", "adipiscing", "elit",
        "sed", "do", "eiusmod", "tempor", "incididunt", "ut", "labore", "et", "dolore",
        "magna", "aliqua", "enim", "ad", "minim", "veniam", "quis", "nostrud",
        "exercitation", "ullamco", "laboris", "nisi", "aliquip", "ex", "ea", "commodo",
        "consequat", "duis", "aute", "irure", "in", "reprehenderit", "voluptate",
        "velit", "esse", "cillum", "eu", "fugiat", "nulla", "pariatur", "excepteur",
        "sint", "occaecat", "cupidatat", "non", "proident", "sunt", "culpa", "qui",
        "officia", "deserunt", "mollit", "anim", "id", "est", "laborum", "curabitur",
        "pretium", "tincidunt", "lacus", "gravida", "orci", "odio", "nullam", "varius",
        "turpis", "pharetra", "diam", "nisl", "suspendisse", "potenti", "maecenas",
        "accumsan", "vel", "facilisis", "volutpat", "blandit", "aliquam", "etiam",
        "erat", "scelerisque", "dictum", "nam", "at", "lectus", "urna", "convallis",
        "tellus", "integer", "feugiat", "morbi", "nunc", "faucibus", "pellentesque",
        "porttitor", "eget", "arcu", "risus", "quam", "quisque", "elementum",
        "pulvinar", "interdum", "posuere", "vitae", "sapien", "auctor", "eros",
        "vulputate", "ultrices", "sagittis", "mi", "felis", "tristique",
    ]

    static let firstNames: [String] = [
        "Amet", "Aurelia", "Aurora", "Clara", "Dolor", "Elit", "Felix", "Ipsum",
        "Julius", "Leo", "Lorem", "Luna", "Magna", "Marcus", "Maximus", "Nemo",
        "Nova", "Sofia", "Vero", "Vita",
    ]

    static let lastNames: [String] = [
        "Adipiscing", "Aliqua", "Aliquip", "Aute", "Cillum", "Commodo", "Consequat",
        "Consectetur", "Dolore", "Duis", "Excepteur", "Fugiat", "Irure", "Labore",
        "Magna", "Nostrud", "Nulla", "Pariatur", "Tempor", "Veniam",
    ]

    static let emailDomains: [String] = [
        "example.com", "example.org", "example.net", "mail.example.com",
    ]

    static let minWordsPerSentence = 8
    static let maxWordsPerSentence = 14
    static let minSentencesPerParagraph = 3
    static let maxSentencesPerParagraph = 5

    // MARK: - 统一入口

    static func generate(_ options: LoremOptions) throws -> String {
        let seed = options.seed ?? randomSeed()
        switch options.kind {
        case .paragraphs:
            return try paragraphs(
                count: options.count,
                seed: seed,
                startWithLoremIpsum: options.startWithLoremIpsum
            ).joined(separator: "\n\n")
        case .sentences:
            return try sentences(
                count: options.count,
                seed: seed,
                startWithLoremIpsum: options.startWithLoremIpsum
            ).joined(separator: " ")
        case .words:
            return try words(
                count: options.count,
                seed: seed,
                startWithLoremIpsum: options.startWithLoremIpsum
            ).joined(separator: " ")
        case .emails:
            return try emails(count: options.count, seed: seed).joined(separator: "\n")
        case .names:
            return try names(count: options.count, seed: seed).joined(separator: "\n")
        }
    }

    // MARK: - 各类生成

    static func words(count: Int, seed: UInt64, startWithLoremIpsum: Bool = false) throws -> [String] {
        try validate(count: count)
        var rng = LoremIpsumRNG(seed: seed)
        var result: [String] = []
        result.reserveCapacity(count)
        if startWithLoremIpsum {
            for word in openingWords where result.count < count {
                result.append(word)
            }
        }
        while result.count < count {
            result.append(latinWords[nextIndex(latinWords.count, using: &rng)])
        }
        return result
    }

    static func sentences(count: Int, seed: UInt64, startWithLoremIpsum: Bool = false) throws -> [String] {
        try validate(count: count)
        var rng = LoremIpsumRNG(seed: seed)
        var result: [String] = []
        result.reserveCapacity(count)
        if startWithLoremIpsum {
            result.append(firstSentence)
        }
        while result.count < count {
            result.append(randomSentence(using: &rng))
        }
        return result
    }

    static func paragraphs(count: Int, seed: UInt64, startWithLoremIpsum: Bool = false) throws -> [String] {
        try validate(count: count)
        var rng = LoremIpsumRNG(seed: seed)
        var result: [String] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            var sentenceList: [String] = []
            if index == 0 && startWithLoremIpsum {
                sentenceList.append(firstSentence)
            }
            let randomCount = minSentencesPerParagraph
                + nextIndex(maxSentencesPerParagraph - minSentencesPerParagraph + 1, using: &rng)
            for _ in 0..<randomCount {
                sentenceList.append(randomSentence(using: &rng))
            }
            result.append(sentenceList.joined(separator: " "))
        }
        return result
    }

    static func emails(count: Int, seed: UInt64) throws -> [String] {
        try validate(count: count)
        var rng = LoremIpsumRNG(seed: seed)
        var result: [String] = []
        result.reserveCapacity(count)
        for _ in 0..<count {
            result.append(nextEmail(using: &rng))
        }
        return result
    }

    static func names(count: Int, seed: UInt64) throws -> [String] {
        try validate(count: count)
        var rng = LoremIpsumRNG(seed: seed)
        var result: [String] = []
        result.reserveCapacity(count)
        for _ in 0..<count {
            result.append(nextName(using: &rng))
        }
        return result
    }

    /// 单个随机邮箱（固定 seed）。
    static func email(seed: UInt64) -> String {
        var rng = LoremIpsumRNG(seed: seed)
        return nextEmail(using: &rng)
    }

    /// 单个随机人名（固定 seed）。
    static func name(seed: UInt64) -> String {
        var rng = LoremIpsumRNG(seed: seed)
        return nextName(using: &rng)
    }

    /// 单个随机句子（固定 seed）。
    static func sentence(seed: UInt64) -> String {
        var rng = LoremIpsumRNG(seed: seed)
        return randomSentence(using: &rng)
    }

    // MARK: - 内部构造

    static func randomSentence(using rng: inout LoremIpsumRNG) -> String {
        let span = maxWordsPerSentence - minWordsPerSentence + 1
        let wordCount = minWordsPerSentence + nextIndex(span, using: &rng)
        var words: [String] = []
        words.reserveCapacity(wordCount)
        for _ in 0..<wordCount {
            words.append(latinWords[nextIndex(latinWords.count, using: &rng)])
        }
        let joined = words.joined(separator: " ")
        let first = String(joined.prefix(1)).uppercased()
        return first + String(joined.dropFirst()) + "."
    }

    private static func nextEmail(using rng: inout LoremIpsumRNG) -> String {
        let first = firstNames[nextIndex(firstNames.count, using: &rng)].lowercased()
        let last = lastNames[nextIndex(lastNames.count, using: &rng)].lowercased()
        let domain = emailDomains[nextIndex(emailDomains.count, using: &rng)]
        return "\(first).\(last)@\(domain)"
    }

    private static func nextName(using rng: inout LoremIpsumRNG) -> String {
        let first = firstNames[nextIndex(firstNames.count, using: &rng)]
        let last = lastNames[nextIndex(lastNames.count, using: &rng)]
        return "\(first) \(last)"
    }

    // MARK: - 基础工具

    private static func validate(count: Int) throws {
        guard countRange.contains(count) else {
            throw LoremIpsumError.invalidCount(count: count, allowed: countRange)
        }
    }

    /// 无偏取模采样（拒绝采样），完全由传入 rng 决定，保证跨平台可复现。
    static func nextIndex(_ upperBound: Int, using rng: inout LoremIpsumRNG) -> Int {
        guard upperBound > 1 else { return 0 }
        let bound = UInt64(upperBound)
        let threshold = (0 &- bound) % bound
        while true {
            let value = rng.next()
            if value >= threshold {
                return Int(value % bound)
            }
        }
    }

    static func randomSeed() -> UInt64 {
        UInt64.random(in: 0...UInt64.max)
    }
}
