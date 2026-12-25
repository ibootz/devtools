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
    fileprivate static let limbBase: UInt64 = 1_000_000_000

    /// 小端肢节，无高位零。
    fileprivate private(set) var limbs: [UInt32]

    /// `limbs` 为小端 10^9 进制肢节，允许带高位零。
    fileprivate init(limbs: [UInt32]) {
        self.limbs = limbs
        normalize()
    }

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

/// 肢节数组的基数换算。逐位乘除是平方级的，几万位就要数秒；这里分块后两两合并，
/// 合并用 Karatsuba 乘法，且只在目标基数下做乘加，不需要大数除法。
private struct LimbRebaser {
    /// 目标基数，不超过 2^32。
    let base: UInt64

    /// 把小端肢节从 `source` 基数换算到 `base` 基数，结果无高位零。
    func convert(_ limbs: [UInt32], from source: UInt64) -> [UInt32] {
        guard source != base else { return limbs }
        let chunkSize = 32
        var chunks = stride(from: 0, to: limbs.count, by: chunkSize).map { start in
            var value: [UInt32] = []
            for limb in limbs[start..<min(start + chunkSize, limbs.count)].reversed() {
                multiplyAdd(&value, by: source, adding: UInt64(limb))
            }
            return value
        }
        // power = source^(每块肢节数)
        var power: [UInt32] = [1]
        if chunks.count > 1 {
            for _ in 0..<chunkSize { multiplyAdd(&power, by: source, adding: 0) }
        }
        while chunks.count > 1 {
            chunks = stride(from: 0, to: chunks.count, by: 2).map { index in
                guard index + 1 < chunks.count else { return chunks[index] }
                var value = multiply(chunks[index + 1][...], power[...])
                add(chunks[index][...], to: &value, at: 0)
                trim(&value)
                return value
            }
            if chunks.count > 1 {
                power = multiply(power[...], power[...])
                trim(&power)
            }
        }
        return chunks.first ?? []
    }

    private func multiplyAdd(_ value: inout [UInt32], by factor: UInt64, adding addend: UInt64) {
        var carry = addend
        for index in value.indices {
            let (quotient, remainder) = (UInt64(value[index]) * factor + carry).quotientAndRemainder(dividingBy: base)
            value[index] = UInt32(remainder)
            carry = quotient
        }
        while carry > 0 {
            value.append(UInt32(carry % base))
            carry /= base
        }
    }

    /// 乘积，长度为两数之和，可能带高位零。
    private func multiply(_ a: ArraySlice<UInt32>, _ b: ArraySlice<UInt32>) -> [UInt32] {
        guard min(a.count, b.count) > 40 else { return schoolbook(a, b) }
        let half = max(a.count, b.count) / 2
        guard min(a.count, b.count) > half else {
            // 长度悬殊：只拆长的一边
            let (long, short) = a.count >= b.count ? (a, b) : (b, a)
            var result = multiply(long.prefix(half), short)
            result.append(contentsOf: repeatElement(0, count: a.count + b.count - result.count))
            add(multiply(long.dropFirst(half), short)[...], to: &result, at: half)
            return result
        }
        let (a0, a1) = (a.prefix(half), a.dropFirst(half))
        let (b0, b1) = (b.prefix(half), b.dropFirst(half))
        let low = multiply(a0, b0)
        let high = multiply(a1, b1)
        // (a0 + a1)(b0 + b1) - low - high = a0·b1 + a1·b0
        var middle = multiply(sum(a0, a1)[...], sum(b0, b1)[...])
        subtract(low, from: &middle)
        subtract(high, from: &middle)
        trim(&middle)

        var result = low + high
        add(middle[...], to: &result, at: half)
        return result
    }

    private func schoolbook(_ a: ArraySlice<UInt32>, _ b: ArraySlice<UInt32>) -> [UInt32] {
        var result = [UInt32](repeating: 0, count: a.count + b.count)
        for (i, x) in a.enumerated() where x != 0 {
            var carry: UInt64 = 0
            var position = i
            for y in b {
                let value = UInt64(x) * UInt64(y) + UInt64(result[position]) + carry
                carry = value / base
                result[position] = UInt32(value - carry * base)
                position += 1
            }
            result[position] = UInt32(carry)
        }
        return result
    }

    private func sum(_ a: ArraySlice<UInt32>, _ b: ArraySlice<UInt32>) -> [UInt32] {
        var result = [UInt32](repeating: 0, count: max(a.count, b.count) + 1)
        result.replaceSubrange(0..<a.count, with: a)
        add(b, to: &result, at: 0)
        return result
    }

    /// 原地加到 `value` 的第 `offset` 个肢节起；调用方保证和不超过 `value` 的长度，否则在末尾补一位。
    private func add(_ addend: ArraySlice<UInt32>, to value: inout [UInt32], at offset: Int) {
        var carry: UInt64 = 0
        var position = offset
        for limb in addend {
            if position == value.count { value.append(0) }
            var digit = UInt64(value[position]) + UInt64(limb) + carry
            carry = digit >= base ? 1 : 0
            if carry == 1 { digit -= base }
            value[position] = UInt32(digit)
            position += 1
        }
        while carry > 0 {
            if position == value.count { value.append(0) }
            let digit = UInt64(value[position]) + 1
            carry = digit == base ? 1 : 0
            value[position] = carry == 1 ? 0 : UInt32(digit)
            position += 1
        }
    }

    /// 原地相减，要求 `value` 不小于 `subtrahend`。
    private func subtract(_ subtrahend: [UInt32], from value: inout [UInt32]) {
        var borrow: UInt64 = 0
        for position in value.indices {
            if position >= subtrahend.count && borrow == 0 { return }
            let limb = (position < subtrahend.count ? UInt64(subtrahend[position]) : 0) + borrow
            let digit = UInt64(value[position])
            borrow = digit < limb ? 1 : 0
            value[position] = UInt32(digit + borrow * base - limb)
        }
    }

    private func trim(_ value: inout [UInt32]) {
        while value.last == 0 { value.removeLast() }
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

    private static let lowercaseDigits = Array("0123456789abcdefghijklmnopqrstuvwxyz".utf8)
    private static let uppercaseDigits = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ".utf8)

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

        var values: [UInt32] = []
        values.reserveCapacity(digits.utf8.count)
        for character in digits {
            guard let digit = digitValue(of: character), digit < base else {
                throw NumberBaseError.invalidDigit(character, base: base)
            }
            values.append(UInt32(digit))
        }
        let (digitsPerLimb, limbBase) = limbLayout(for: base)
        let limbs = stride(from: values.count, to: 0, by: -digitsPerLimb).map { end in
            values[max(0, end - digitsPerLimb)..<end].reduce(0) { $0 * UInt32(base) + $1 }
        }
        let magnitude = BigUInt(
            limbs: LimbRebaser(base: BigUInt.limbBase).convert(limbs, from: limbBase)
        )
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
        let (digitsPerLimb, limbBase) = limbLayout(for: base)
        let limbs = LimbRebaser(base: limbBase).convert(value.limbs, from: BigUInt.limbBase)

        var result: [UInt8] = []
        result.reserveCapacity(limbs.count * digitsPerLimb)
        for limb in limbs {
            var remaining = Int(limb)
            for _ in 0..<digitsPerLimb {
                result.append(alphabet[remaining % base])
                remaining /= base
            }
        }
        while result.last == UInt8(ascii: "0") { result.removeLast() }
        result.reverse()
        return String(decoding: result, as: UTF8.self)
    }

    /// 一个肢节能装下的位数，以及对应的基数 base^位数（不超过 UInt32）。
    private static func limbLayout(for base: Int) -> (digits: Int, base: UInt64) {
        var digits = 1
        var limbBase = UInt64(base)
        while limbBase * UInt64(base) <= UInt64(UInt32.max) {
            limbBase *= UInt64(base)
            digits += 1
        }
        return (digits, limbBase)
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
        // 带组合附加符的字符 asciiValue 为 nil
        guard let byte = character.asciiValue else { return nil }
        switch byte {
        case 48...57: return Int(byte) - 48
        case 65...90: return Int(byte) - 55
        case 97...122: return Int(byte) - 87
        default: return nil
        }
    }
}
