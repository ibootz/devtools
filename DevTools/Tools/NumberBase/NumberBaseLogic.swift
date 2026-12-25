import Foundation

/// 进制转换的错误类型。
enum NumberBaseError: Error, LocalizedError, Equatable {
    case emptyInput
    case baseOutOfRange(Int)
    case invalidDigit(Character, base: Int)
    case prefixMismatch(String, base: Int)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "输入为空。"
        case .baseOutOfRange(let base):
            return "进制超出范围（2–36）：\(base)。"
        case .invalidDigit(let character, let base):
            return "字符「\(character)」不是 \(base) 进制中的有效数字。"
        case .prefixMismatch(let prefix, let base):
            return "前缀 \(prefix) 与所选 \(base) 进制不匹配。"
        }
    }
}

/// 任意精度非负整数：以 10^9 为基数的肢节（limb）表示，小端存储。
struct BigUInt: Equatable {
    private static let limbBase: UInt64 = 1_000_000_000

    /// 小端肢节，无高位零。
    private var limbs: [UInt32]

    init() {
        limbs = []
    }

    init(_ value: UInt64) {
        limbs = []
        var remaining = value
        while remaining > 0 {
            limbs.append(UInt32(remaining % BigUInt.limbBase))
            remaining /= BigUInt.limbBase
        }
    }

    var isZero: Bool { limbs.isEmpty }

    /// 十进制字符串（无前导零，零为 "0"）。
    var decimalString: String {
        guard !isZero else { return "0" }
        var parts: [String] = []
        parts.reserveCapacity(limbs.count)
        for (index, limb) in limbs.enumerated().reversed() {
            if index == limbs.count - 1 {
                parts.append(String(limb))
            } else {
                let text = String(limb)
                parts.append(String(repeating: "0", count: 9 - text.count) + text)
            }
        }
        return parts.joined()
    }

    /// 原地乘以一个 32 位整数。
    mutating func multiply(by multiplier: UInt32) {
        guard !isZero, multiplier != 0 else {
            limbs = []
            return
        }
        let factor = UInt64(multiplier)
        var carry: UInt64 = 0
        for index in 0..<limbs.count {
            let product = UInt64(limbs[index]) * factor + carry
            limbs[index] = UInt32(product % BigUInt.limbBase)
            carry = product / BigUInt.limbBase
        }
        while carry > 0 {
            limbs.append(UInt32(carry % BigUInt.limbBase))
            carry /= BigUInt.limbBase
        }
    }

    /// 原地加上一个 32 位整数。
    mutating func add(_ value: UInt32) {
        var carry = UInt64(value)
        var index = 0
        while carry > 0 {
            if index < limbs.count {
                let sum = UInt64(limbs[index]) + carry
                limbs[index] = UInt32(sum % BigUInt.limbBase)
                carry = sum / BigUInt.limbBase
            } else {
                limbs.append(UInt32(carry % BigUInt.limbBase))
                carry /= BigUInt.limbBase
            }
            index += 1
        }
    }

    /// 除以一个 32 位整数，返回商与余数。
    func divided(by divisor: UInt32) -> (quotient: BigUInt, remainder: UInt32) {
        precondition(divisor > 0, "divisor must be positive")
        guard !isZero else { return (BigUInt(), 0) }
        if limbs.count == 1 && limbs[0] < divisor {
            return (BigUInt(), limbs[0])
        }
        var quotientLimbs = [UInt32](repeating: 0, count: limbs.count)
        let divisor64 = UInt64(divisor)
        var remainder: UInt64 = 0
        for index in stride(from: limbs.count - 1, through: 0, by: -1) {
            let current = remainder * BigUInt.limbBase + UInt64(limbs[index])
            quotientLimbs[index] = UInt32(current / divisor64)
            remainder = current % divisor64
        }
        var quotient = BigUInt()
        quotient.limbs = quotientLimbs
        quotient.normalize()
        return (quotient, UInt32(remainder))
    }

    private mutating func normalize() {
        while let last = limbs.last, last == 0 {
            limbs.removeLast()
        }
    }
}

/// 解析后的有符号大整数。
struct ParsedNumber: Equatable {
    let isNegative: Bool
    let magnitude: BigUInt
}

/// 某种进制下的转换结果。
struct BaseConversion: Equatable, Identifiable {
    let base: Int
    let name: String
    let value: String

    var id: Int { base }
}

/// 2–36 进制任意精度整数转换的纯逻辑实现。
enum NumberBaseLogic {

    static let minBase = 2
    static let maxBase = 36

    /// 常用输出进制：二进制、八进制、十进制、十六进制。
    static let commonBases = [2, 8, 10, 16]

    private static let lowercaseDigits = Array("0123456789abcdefghijklmnopqrstuvwxyz")
    private static let uppercaseDigits = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ")

    // MARK: - 解析

    /// 解析输入字符串：支持可选正负号、`0b`/`0o`/`0x` 前缀（须与 base 一致）与下划线分隔符。
    static func parse(_ input: String, base: Int) throws -> ParsedNumber {
        guard (minBase...maxBase).contains(base) else {
            throw NumberBaseError.baseOutOfRange(base)
        }
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw NumberBaseError.emptyInput
        }

        var isNegative = false
        if text.hasPrefix("-") {
            isNegative = true
            text.removeFirst()
        } else if text.hasPrefix("+") {
            text.removeFirst()
        }
        text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else {
            throw NumberBaseError.emptyInput
        }

        let lower = text.lowercased()
        let prefixes: [(prefix: String, base: Int)] = [("0x", 16), ("0b", 2), ("0o", 8)]
        for item in prefixes where lower.hasPrefix(item.prefix) {
            guard item.base == base else {
                throw NumberBaseError.prefixMismatch(item.prefix, base: base)
            }
            text = String(text.dropFirst(2))
            break
        }

        let digits = text.filter { $0 != "_" }
        guard !digits.isEmpty else {
            throw NumberBaseError.emptyInput
        }

        var magnitude = BigUInt()
        let multiplier = UInt32(base)
        for character in digits {
            guard let digit = digitValue(of: character), digit < base else {
                throw NumberBaseError.invalidDigit(character, base: base)
            }
            magnitude.multiply(by: multiplier)
            magnitude.add(UInt32(digit))
        }
        if magnitude.isZero {
            isNegative = false
        }
        return ParsedNumber(isNegative: isNegative, magnitude: magnitude)
    }

    // MARK: - 格式化

    /// 把解析后的数字格式化为目标进制字符串。
    /// - Parameters:
    ///   - uppercase: 大于 9 的数字是否大写（A–Z），前缀始终保持小写。
    ///   - groupSize: 每多少位分组；≤0 表示不分组。
    ///   - groupSeparator: 分组分隔符。
    ///   - includePrefix: 是否添加 `0b`/`0o`/`0x` 前缀（仅 2/8/16 进制有前缀）。
    static func format(
        _ parsed: ParsedNumber,
        base: Int,
        uppercase: Bool = false,
        groupSize: Int = 0,
        groupSeparator: String = " ",
        includePrefix: Bool = false
    ) throws -> String {
        guard (minBase...maxBase).contains(base) else {
            throw NumberBaseError.baseOutOfRange(base)
        }
        let raw = digits(of: parsed.magnitude, base: base, uppercase: uppercase)
        let grouped = group(raw, size: groupSize, separator: groupSeparator)
        let prefix = includePrefix ? (prefixFor(base: base) ?? "") : ""
        let sign = parsed.isNegative ? "-" : ""
        return sign + prefix + grouped
    }

    /// 单步转换：从 `fromBase` 解析，输出到 `toBase`。
    static func convert(
        _ input: String,
        fromBase: Int,
        toBase: Int,
        uppercase: Bool = false,
        groupSize: Int = 0,
        groupSeparator: String = " ",
        includePrefix: Bool = false
    ) throws -> String {
        let parsed = try parse(input, base: fromBase)
        return try format(
            parsed,
            base: toBase,
            uppercase: uppercase,
            groupSize: groupSize,
            groupSeparator: groupSeparator,
            includePrefix: includePrefix
        )
    }

    /// 一次输出 2、8、10、16 四个常用进制的转换结果。
    static func convertAll(
        _ input: String,
        fromBase: Int,
        uppercase: Bool = false,
        groupSize: Int = 0,
        groupSeparator: String = " ",
        includePrefix: Bool = false
    ) throws -> [BaseConversion] {
        let parsed = try parse(input, base: fromBase)
        return try commonBases.map { base in
            let value = try format(
                parsed,
                base: base,
                uppercase: uppercase,
                groupSize: groupSize,
                groupSeparator: groupSeparator,
                includePrefix: includePrefix
            )
            return BaseConversion(base: base, name: baseName(base), value: value)
        }
    }

    // MARK: - 辅助

    /// 常用进制的英文名称。
    static func baseName(_ base: Int) -> String {
        switch base {
        case 2: return "Binary"
        case 8: return "Octal"
        case 10: return "Decimal"
        case 16: return "Hexadecimal"
        default: return "Base \(base)"
        }
    }

    /// 2/8/16 进制的前缀，其余返回 nil。
    static func prefixFor(base: Int) -> String? {
        switch base {
        case 2: return "0b"
        case 8: return "0o"
        case 16: return "0x"
        default: return nil
        }
    }

    private static func digits(of value: BigUInt, base: Int, uppercase: Bool) -> String {
        guard !value.isZero else { return "0" }
        let alphabet = uppercase ? uppercaseDigits : lowercaseDigits
        var current = value
        var result: [Character] = []
        let divisor = UInt32(base)
        while !current.isZero {
            let (quotient, remainder) = current.divided(by: divisor)
            result.append(alphabet[Int(remainder)])
            current = quotient
        }
        return String(result.reversed())
    }

    private static func group(_ text: String, size: Int, separator: String) -> String {
        guard size > 0, text.count > size, !separator.isEmpty else {
            return text
        }
        let characters = Array(text)
        let firstGroupLength = characters.count % size == 0 ? size : characters.count % size
        var result = ""
        result.reserveCapacity(text.count + (characters.count / size) * separator.count)
        result.append(contentsOf: characters[0..<firstGroupLength])
        var index = firstGroupLength
        while index < characters.count {
            result.append(separator)
            result.append(contentsOf: characters[index..<(index + size)])
            index += size
        }
        return result
    }

    private static func digitValue(of character: Character) -> Int? {
        for scalar in character.unicodeScalars {
            switch scalar.value {
            case 48...57:
                return Int(scalar.value - 48)
            case 65...90:
                return Int(scalar.value - 55)
            case 97...122:
                return Int(scalar.value - 87)
            default:
                return nil
            }
        }
        return nil
    }
}
