import Foundation

/// 字符集类别。
enum RandomCharacterCategory: String, CaseIterable, Identifiable {
    case uppercase
    case lowercase
    case digits
    case symbols

    var id: String { rawValue }

    var title: String {
        switch self {
        case .uppercase: return "大写字母 (A-Z)"
        case .lowercase: return "小写字母 (a-z)"
        case .digits: return "数字 (0-9)"
        case .symbols: return "符号"
        }
    }

    /// 该类别的全部字符（无重复）。
    var characters: String {
        switch self {
        case .uppercase: return "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        case .lowercase: return "abcdefghijklmnopqrstuvwxyz"
        case .digits: return "0123456789"
        case .symbols: return "!@#$%^&*()-_=+[]{}|;:,.<>?/~"
        }
    }
}

struct RandomStringOptions: Equatable {
    var length: Int = 16
    var count: Int = 1
    var categories: Set<RandomCharacterCategory> = [.uppercase, .lowercase, .digits]
    var includeCustomCharacters: Bool = false
    var customCharacters: String = ""
    var excludeConfusingCharacters: Bool = false
    /// 要求每个类别（含自定义字符池）在每条结果中至少出现一个字符。
    var requireAtLeastOnePerCategory: Bool = false
    /// 为 nil 时每次生成取新的随机种子。
    var seed: UInt64? = nil
}

struct RandomStringResult: Equatable {
    let strings: [String]
    /// 每条字符串的熵估计（bits）：length × log2(字符池大小)。
    let entropyBits: Double
    /// 去重后的字符池大小。
    let poolSize: Int
}

enum RandomStringGeneratorError: LocalizedError, Equatable {
    case invalidLength(length: Int)
    case invalidCount(count: Int)
    case customCharactersEmpty
    case noCharacterPool
    case lengthTooShort(length: Int, minimum: Int)

    var errorDescription: String? {
        switch self {
        case .invalidLength(let length):
            return "长度 \(length) 超出范围，有效范围为 \(RandomStringGeneratorLogic.minLength)～\(RandomStringGeneratorLogic.maxLength)"
        case .invalidCount(let count):
            return "数量 \(count) 超出范围，有效范围为 \(RandomStringGeneratorLogic.minCount)～\(RandomStringGeneratorLogic.maxCount)"
        case .customCharactersEmpty:
            return "已启用自定义字符集，但自定义字符为空"
        case .noCharacterPool:
            return "可用字符池为空，请至少启用一个字符类别或输入自定义字符"
        case .lengthTooShort(let length, let minimum):
            return "已启用「每类至少一个」，长度至少需要 \(minimum)，当前长度为 \(length)"
        }
    }
}

/// 自实现的确定性伪随机数生成器（SplitMix64）。
struct RandomStringRNG: RandomNumberGenerator {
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

/// 纯逻辑：按字符集类别、自定义字符集、排除易混淆字符、每类至少一个等配置生成随机字符串。
enum RandomStringGeneratorLogic {

    static let minLength = 1
    static let maxLength = 256
    static let minCount = 1
    static let maxCount = 1000

    /// 易混淆字符：数字 0、大写 O、小写 o、数字 1、小写 l、大写 I、竖线 |。
    static let confusingCharacters: Set<Character> = ["0", "O", "o", "1", "l", "I", "|"]

    // MARK: - 字符池

    /// 去重、按首次出现顺序保留；excludeConfusing 为 true 时剔除易混淆字符。
    static func sanitize(_ characters: String, excludeConfusing: Bool) -> [Character] {
        var seen = Set<Character>()
        var result: [Character] = []
        for ch in characters {
            if excludeConfusing && confusingCharacters.contains(ch) { continue }
            if seen.insert(ch).inserted { result.append(ch) }
        }
        return result
    }

    /// 按固定类别顺序（大写、小写、数字、符号、自定义）构建非空字符池。
    static func pools(for options: RandomStringOptions) throws -> [[Character]] {
        var pools: [[Character]] = []
        for category in RandomCharacterCategory.allCases where options.categories.contains(category) {
            let chars = sanitize(category.characters, excludeConfusing: options.excludeConfusingCharacters)
            if !chars.isEmpty { pools.append(chars) }
        }
        if options.includeCustomCharacters {
            if options.customCharacters.isEmpty {
                throw RandomStringGeneratorError.customCharactersEmpty
            }
            let custom = sanitize(options.customCharacters, excludeConfusing: options.excludeConfusingCharacters)
            if !custom.isEmpty {
                pools.append(custom)
            } else if pools.isEmpty {
                throw RandomStringGeneratorError.noCharacterPool
            }
        }
        return pools
    }

    // MARK: - 生成

    static func generate(_ options: RandomStringOptions) throws -> RandomStringResult {
        guard (minLength...maxLength).contains(options.length) else {
            throw RandomStringGeneratorError.invalidLength(length: options.length)
        }
        guard (minCount...maxCount).contains(options.count) else {
            throw RandomStringGeneratorError.invalidCount(count: options.count)
        }

        let pools = try pools(for: options)
        guard !pools.isEmpty else {
            throw RandomStringGeneratorError.noCharacterPool
        }
        if options.requireAtLeastOnePerCategory && options.length < pools.count {
            throw RandomStringGeneratorError.lengthTooShort(length: options.length, minimum: pools.count)
        }

        let combined = uniqueCombined(pools)
        let seed = options.seed ?? randomSeed()
        var rng = RandomStringRNG(seed: seed)
        var strings: [String] = []
        strings.reserveCapacity(options.count)
        for _ in 0..<options.count {
            strings.append(
                makeString(
                    length: options.length,
                    pools: pools,
                    combined: combined,
                    requireOnePerPool: options.requireAtLeastOnePerCategory,
                    using: &rng
                )
            )
        }
        return RandomStringResult(
            strings: strings,
            entropyBits: entropyBits(length: options.length, poolSize: combined.count),
            poolSize: combined.count
        )
    }

    private static func uniqueCombined(_ pools: [[Character]]) -> [Character] {
        var seen = Set<Character>()
        var combined: [Character] = []
        for pool in pools {
            for ch in pool where seen.insert(ch).inserted {
                combined.append(ch)
            }
        }
        return combined
    }

    private static func makeString(
        length: Int,
        pools: [[Character]],
        combined: [Character],
        requireOnePerPool: Bool,
        using rng: inout RandomStringRNG
    ) -> String {
        var chars: [Character] = []
        chars.reserveCapacity(length)
        if requireOnePerPool {
            for pool in pools {
                chars.append(pool[nextIndex(pool.count, using: &rng)])
            }
        }
        while chars.count < length {
            chars.append(combined[nextIndex(combined.count, using: &rng)])
        }
        // Fisher-Yates 洗牌，避免「每类至少一个」的首批字符总在前几位
        if chars.count > 1 {
            for i in stride(from: chars.count - 1, through: 1, by: -1) {
                let j = nextIndex(i + 1, using: &rng)
                if i != j { chars.swapAt(i, j) }
            }
        }
        return String(chars)
    }

    // MARK: - 熵与工具

    /// 每条字符串的熵估计（bits）：length × log2(poolSize)。池大小 ≤ 1 时为 0。
    static func entropyBits(length: Int, poolSize: Int) -> Double {
        guard length > 0, poolSize > 1 else { return 0 }
        return Double(length) * log2(Double(poolSize))
    }

    /// 无偏取模采样（拒绝采样），完全由传入 rng 决定。
    static func nextIndex(_ upperBound: Int, using rng: inout RandomStringRNG) -> Int {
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
