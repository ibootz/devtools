import Foundation
import CryptoKit

/// UUID/ULID/Nano ID/ObjectID 生成与解码的错误类型。
enum UUIDToolError: Error, LocalizedError, Equatable {
    case emptyInput
    case invalidInput(String)
    case invalidUUID(String)
    case invalidULID(String)
    case invalidObjectID(String)
    case emptyName
    case invalidNodeLength(Int)
    case timestampOutOfRange
    case invalidNanoIDSize(Int)
    case emptyAlphabet
    case randomExhausted

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "输入为空。"
        case .invalidInput(let value):
            return "无法识别的标识符：\(value)"
        case .invalidUUID(let value):
            return "无效的 UUID：\(value)"
        case .invalidULID(let value):
            return "无效的 ULID：\(value)"
        case .invalidObjectID(let value):
            return "无效的 ObjectID：\(value)"
        case .emptyName:
            return "name 不能为空。"
        case .invalidNodeLength(let count):
            return "node 必须是 6 个字节，当前为 \(count) 个字节。"
        case .timestampOutOfRange:
            return "时间戳超出该格式可表示的范围。"
        case .invalidNanoIDSize(let size):
            return "Nano ID 长度必须大于 0，当前为 \(size)。"
        case .emptyAlphabet:
            return "Nano ID 字母表不能为空。"
        case .randomExhausted:
            return "随机字节不足，无法生成指定长度的 Nano ID。"
        }
    }
}

/// 可注入的随机字节源：默认使用系统安全随机数，测试可传入固定序列。
struct RandomSource {
    private let generator: (Int) -> [UInt8]

    init(_ generator: @escaping (Int) -> [UInt8]) {
        self.generator = generator
    }

    /// 取恰好 `count` 个字节；生成器返回不足时循环补齐，返回多余时截断。
    func bytes(_ count: Int) -> [UInt8] {
        guard count > 0 else { return [] }
        let raw = generator(count)
        if raw.count == count { return raw }
        if raw.isEmpty { return [UInt8](repeating: 0, count: count) }
        return (0..<count).map { raw[$0 % raw.count] }
    }

    /// 系统安全随机源。
    static let secure = RandomSource { count in
        var rng = SystemRandomNumberGenerator()
        return (0..<count).map { _ in UInt8.random(in: 0...255, using: &rng) }
    }

    /// 每个字节都是固定值。
    static func constant(_ byte: UInt8) -> RandomSource {
        RandomSource { count in [UInt8](repeating: byte, count: count) }
    }

    /// 循环重复给定的字节序列。
    static func repeating(_ values: [UInt8]) -> RandomSource {
        RandomSource { count in
            guard !values.isEmpty else { return [UInt8](repeating: 0, count: count) }
            return (0..<count).map { values[$0 % values.count] }
        }
    }
}

/// 可生成的标识符类型。
enum UUIDGenerateKind: String, CaseIterable, Identifiable {
    case uuidV1
    case uuidV3
    case uuidV4
    case uuidV5
    case ulid
    case nanoID
    case objectID

    var id: String { rawValue }

    var title: String {
        switch self {
        case .uuidV1: return "UUID v1"
        case .uuidV3: return "UUID v3 (MD5)"
        case .uuidV4: return "UUID v4"
        case .uuidV5: return "UUID v5 (SHA-1)"
        case .ulid: return "ULID"
        case .nanoID: return "Nano ID"
        case .objectID: return "MongoDB ObjectID"
        }
    }

    var isUUID: Bool {
        switch self {
        case .uuidV1, .uuidV3, .uuidV4, .uuidV5: return true
        default: return false
        }
    }
}

/// UUID 解码结果。
struct DecodedUUID: Equatable {
    let normalized: String
    let raw: String
    let version: Int
    let versionDescription: String
    let variant: String
    /// 仅 UUID v1 有值：自 UUID 纪元（1582-10-15T00:00:00Z）起的毫秒数换算到 Unix 毫秒。
    let timestampMilliseconds: Int64?
    let timestamp: Date?
    /// 仅 UUID v1 有值：14 位时钟序列。
    let clockSequence: Int?
    /// 仅 UUID v1 有值：6 字节 node，格式 `xx:xx:xx:xx:xx:xx` 小写。
    let node: String?
}

/// ULID 解码结果。
struct DecodedULID: Equatable {
    let normalized: String
    let timestampMilliseconds: UInt64
    let timestamp: Date
    /// 后 16 位 Crockford Base32 随机部分（规范化大写）。
    let randomness: String
    /// 80 位随机部分的 20 位十六进制小写。
    let randomBytesHex: String
}

/// MongoDB ObjectID 解码结果。
struct DecodedObjectID: Equatable {
    let normalized: String
    let timestampSeconds: UInt32
    let timestamp: Date
    /// 中间 5 字节进程随机值的 10 位十六进制小写。
    let randomHex: String
    /// 末 3 字节计数器（24 位）。
    let counter: UInt32
}

/// 自动识别的标识符类型。
enum DecodedIdentifier: Equatable {
    case uuid(DecodedUUID)
    case ulid(DecodedULID)
    case objectID(DecodedObjectID)
}

/// UUID / ULID / Nano ID / ObjectID 的纯逻辑实现，无 UI 依赖。
enum UUIDToolLogic {

    // MARK: - 常量

    enum Namespace {
        static let dns = "6ba7b810-9dad-11d1-80b4-00c04fd430c8"
        static let url = "6ba7b811-9dad-11d1-80b4-00c04fd430c8"
        static let oid = "6ba7b812-9dad-11d1-80b4-00c04fd430c8"
        static let x500 = "6ba7b814-9dad-11d1-80b4-00c04fd430c8"
    }

    /// Crockford Base32 字母表（ULID 用）。
    static let crockfordAlphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

    /// Nano ID 默认字母表（64 个字符，URL 安全）。
    static let defaultNanoIDAlphabet = "_-0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"

    private static let base32Alphabet = Array(crockfordAlphabet)
    private static let lowercaseHexDigits = Array("0123456789abcdef")

    /// UUID 纪元（1582-10-15T00:00:00Z）与 Unix 纪元相差的毫秒数。
    private static let uuidEpochOffsetMilliseconds: Int64 = 12_219_292_800_000

    /// 48 位毫秒时间戳的最大值。
    private static let maxTimestampMilliseconds: Int64 = 0xFFFF_FFFF_FFFF

    // MARK: - 批量生成

    /// 单次批量生成允许的数量。
    static let batchCountRange = 1...100

    /// 批量生成标识符。
    /// - Parameters:
    ///   - count: 数量，超出 `batchCountRange` 时夹取到边界。
    ///   - uppercase: 是否输出大写，只作用于 UUID 类。
    ///   - namespace: 仅 UUID v3 / v5 使用。
    ///   - name: 仅 UUID v3 / v5 使用。
    ///   - random: 随机字节源，测试可注入固定值。
    static func generate(
        _ kind: UUIDGenerateKind,
        count: Int,
        uppercase: Bool = false,
        namespace: String = Namespace.dns,
        name: String = "",
        random: RandomSource = .secure
    ) throws -> [String] {
        let total = min(max(count, batchCountRange.lowerBound), batchCountRange.upperBound)
        return try (0..<total).map { _ in
            let value: String
            switch kind {
            case .uuidV1: value = try uuidV1(random: random)
            case .uuidV3: value = try uuidV3(namespace: namespace, name: name)
            case .uuidV4: value = uuidV4(random: random)
            case .uuidV5: value = try uuidV5(namespace: namespace, name: name)
            case .ulid: value = try ulid(random: random)
            case .nanoID: value = try nanoID(random: random)
            case .objectID: value = try objectID(random: random)
            }
            return kind.isUUID && uppercase ? value.uppercased() : value
        }
    }

    // MARK: - UUID 生成

    /// 生成 UUID v1（时间 + 时钟序列 + node）。
    /// - Parameters:
    ///   - timestamp: 时间，按毫秒精度换算为 100 纳秒计时。
    ///   - clockSequence: 14 位时钟序列；传 nil 时从 `random` 取 2 字节。
    ///   - node: 6 字节 node；传 nil 时从 `random` 取 6 字节。
    ///   - random: 随机字节源，测试可注入固定值。
    static func uuidV1(
        timestamp: Date = Date(),
        clockSequence: UInt16? = nil,
        node: [UInt8]? = nil,
        random: RandomSource = .secure
    ) throws -> String {
        let unixMillis = try unixMilliseconds(timestamp)
        let epochMillis = unixMillis + uuidEpochOffsetMilliseconds
        guard epochMillis >= 0, epochMillis <= maxTimestampMilliseconds else {
            throw UUIDToolError.timestampOutOfRange
        }
        let ticks = UInt64(epochMillis) * 10_000
        guard ticks < (1 << 60) else {
            throw UUIDToolError.timestampOutOfRange
        }

        let timeLow = UInt32(ticks & 0xFFFF_FFFF)
        let timeMid = UInt16((ticks >> 32) & 0xFFFF)
        let timeHi = UInt16((ticks >> 48) & 0x0FFF) | 0x1000

        let sequence: UInt16
        if let clockSequence = clockSequence {
            sequence = clockSequence & 0x3FFF
        } else {
            let bytes = random.bytes(2)
            sequence = UInt16((UInt16(bytes[0]) << 8) | UInt16(bytes[1])) & 0x3FFF
        }

        var nodeBytes: [UInt8]
        if let node = node {
            guard node.count == 6 else {
                throw UUIDToolError.invalidNodeLength(node.count)
            }
            nodeBytes = node
        } else {
            nodeBytes = random.bytes(6)
            // RFC 9562 §6.10：随机 node 必须置多播位，避免与真实 MAC 地址冲突
            nodeBytes[0] |= 0x01
        }

        var bytes: [UInt8] = [
            UInt8((timeLow >> 24) & 0xFF),
            UInt8((timeLow >> 16) & 0xFF),
            UInt8((timeLow >> 8) & 0xFF),
            UInt8(timeLow & 0xFF),
            UInt8((timeMid >> 8) & 0xFF),
            UInt8(timeMid & 0xFF),
            UInt8((timeHi >> 8) & 0xFF),
            UInt8(timeHi & 0xFF),
            UInt8(0x80 | ((sequence >> 8) & 0x3F)),
            UInt8(sequence & 0xFF),
        ]
        bytes.append(contentsOf: nodeBytes)
        return formatUUID(bytes)
    }

    /// 生成 UUID v4（随机）。
    static func uuidV4(random: RandomSource = .secure) -> String {
        var bytes = random.bytes(16)
        bytes[6] = (bytes[6] & 0x0F) | 0x40
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return formatUUID(bytes)
    }

    /// 生成 UUID v3（基于名字，MD5）。
    static func uuidV3(namespace: String, name: String) throws -> String {
        try nameBasedUUID(version: 3, namespace: namespace, name: name)
    }

    /// 生成 UUID v5（基于名字，SHA-1）。
    static func uuidV5(namespace: String, name: String) throws -> String {
        try nameBasedUUID(version: 5, namespace: namespace, name: name)
    }

    private static func nameBasedUUID(version: Int, namespace: String, name: String) throws -> String {
        let namespaceBytes = try parseUUIDBytes(namespace)
        guard !name.isEmpty else {
            throw UUIDToolError.emptyName
        }
        let combined = Data(namespaceBytes) + Data(name.utf8)
        var digest: [UInt8]
        if version == 3 {
            digest = Array(Insecure.MD5.hash(data: combined))
        } else {
            digest = Array(Insecure.SHA1.hash(data: combined))
        }
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | UInt8((version & 0x0F) << 4)
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return formatUUID(bytes)
    }

    // MARK: - ULID

    /// 生成 ULID：48 位毫秒时间戳 + 80 位随机数，共 26 个 Crockford Base32 字符（大写）。
    static func ulid(timestamp: Date = Date(), random: RandomSource = .secure) throws -> String {
        let millis = try unixMilliseconds(timestamp)
        guard millis >= 0, millis <= maxTimestampMilliseconds else {
            throw UUIDToolError.timestampOutOfRange
        }
        let value = UInt64(millis)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(16)
        for shift in stride(from: 40, through: 0, by: -8) {
            bytes.append(UInt8((value >> UInt64(shift)) & 0xFF))
        }
        bytes.append(contentsOf: random.bytes(10))
        return base32Encode(bytes)
    }

    /// 解码 ULID，返回毫秒时间戳与随机部分。
    static func decodeULID(_ input: String) throws -> DecodedULID {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw UUIDToolError.emptyInput }
        let upper = trimmed.uppercased()
        let chars = Array(upper)
        // ı、ſ 等字符大写后会变成 ASCII 字母，须在原文上判断
        guard chars.count == 26, trimmed.utf8.allSatisfy({ $0 < 0x80 }) else {
            throw UUIDToolError.invalidULID(trimmed)
        }
        var values: [UInt8] = []
        values.reserveCapacity(26)
        for ch in chars {
            guard let value = crockfordValue(of: ch) else {
                throw UUIDToolError.invalidULID(trimmed)
            }
            values.append(value)
        }
        // 26 个字符共 130 位，首字符仅允许低 3 位有效（0...7），否则超过 48 位时间戳范围。
        guard values[0] <= 7 else {
            throw UUIDToolError.invalidULID(trimmed)
        }
        var milliseconds: UInt64 = 0
        for i in 0..<10 {
            milliseconds = (milliseconds << 5) | UInt64(values[i])
        }
        var buffer: UInt64 = 0
        var bitCount = 0
        var randomBytes: [UInt8] = []
        randomBytes.reserveCapacity(10)
        for i in 10..<26 {
            buffer = (buffer << 5) | UInt64(values[i])
            bitCount += 5
            while bitCount >= 8 {
                bitCount -= 8
                randomBytes.append(UInt8((buffer >> UInt64(bitCount)) & 0xFF))
                buffer &= bitCount == 0 ? 0 : ((1 << UInt64(bitCount)) - 1)
            }
        }
        let normalized = String(values.map { base32Alphabet[Int($0)] })
        let randomness = String(normalized.suffix(16))
        return DecodedULID(
            normalized: normalized,
            timestampMilliseconds: milliseconds,
            timestamp: Date(timeIntervalSince1970: Double(milliseconds) / 1000),
            randomness: randomness,
            randomBytesHex: hexString(randomBytes)
        )
    }

    // MARK: - Nano ID

    /// 生成 Nano ID。
    /// - Parameters:
    ///   - size: 长度，默认 21。
    ///   - alphabet: 字符集，默认 64 字符 URL 安全字母表。
    ///   - random: 随机字节源；使用拒绝采样避免取模偏差。
    static func nanoID(
        size: Int = 21,
        alphabet: String = defaultNanoIDAlphabet,
        random: RandomSource = .secure
    ) throws -> String {
        guard size > 0 else {
            throw UUIDToolError.invalidNanoIDSize(size)
        }
        let characters = Array(alphabet)
        guard !characters.isEmpty else {
            throw UUIDToolError.emptyAlphabet
        }
        let mask = powerOfTwoMask(for: characters.count)
        var result = ""
        result.reserveCapacity(size)
        let batchSize = max(size * 2, 16)
        var rounds = 0
        let maxRounds = 1024
        while result.count < size && rounds < maxRounds {
            let bytes = random.bytes(batchSize)
            for byte in bytes {
                guard result.count < size else { break }
                let index = Int(byte) & mask
                if index < characters.count {
                    result.append(characters[index])
                }
            }
            rounds += 1
        }
        guard result.count == size else {
            throw UUIDToolError.randomExhausted
        }
        return result
    }

    // MARK: - MongoDB ObjectID

    /// 生成 24 位十六进制 MongoDB ObjectID：4 字节时间 + 5 字节随机 + 3 字节计数器。
    /// - Parameters:
    ///   - timestamp: 秒级时间。
    ///   - random: 随机字节源；`counter` 为 nil 时也会从中取 3 字节计数器。
    ///   - counter: 24 位计数器；传 nil 时随机生成。
    static func objectID(
        timestamp: Date = Date(),
        random: RandomSource = .secure,
        counter: UInt32? = nil
    ) throws -> String {
        let secondsValue = timestamp.timeIntervalSince1970.rounded(.down)
        guard secondsValue >= 0, secondsValue <= Double(UInt32.max) else {
            throw UUIDToolError.timestampOutOfRange
        }
        let seconds = UInt32(secondsValue)
        let randomPart = random.bytes(5)
        let counterValue: UInt32
        if let counter = counter {
            counterValue = counter & 0x00FF_FFFF
        } else {
            let bytes = random.bytes(3)
            counterValue = (UInt32(bytes[0]) << 16) | (UInt32(bytes[1]) << 8) | UInt32(bytes[2])
        }
        var bytes: [UInt8] = [
            UInt8((seconds >> 24) & 0xFF),
            UInt8((seconds >> 16) & 0xFF),
            UInt8((seconds >> 8) & 0xFF),
            UInt8(seconds & 0xFF),
        ]
        bytes.append(contentsOf: randomPart)
        bytes.append(UInt8((counterValue >> 16) & 0xFF))
        bytes.append(UInt8((counterValue >> 8) & 0xFF))
        bytes.append(UInt8(counterValue & 0xFF))
        return hexString(bytes)
    }

    /// 解码 24 位十六进制 ObjectID。
    static func decodeObjectID(_ input: String) throws -> DecodedObjectID {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw UUIDToolError.emptyInput }
        guard trimmed.count == 24, let bytes = hexBytes(from: trimmed), bytes.count == 12 else {
            throw UUIDToolError.invalidObjectID(trimmed)
        }
        let seconds = (UInt32(bytes[0]) << 24)
            | (UInt32(bytes[1]) << 16)
            | (UInt32(bytes[2]) << 8)
            | UInt32(bytes[3])
        let randomHex = hexString(Array(bytes[4..<9]))
        let counter = (UInt32(bytes[9]) << 16)
            | (UInt32(bytes[10]) << 8)
            | UInt32(bytes[11])
        return DecodedObjectID(
            normalized: hexString(bytes),
            timestampSeconds: seconds,
            timestamp: Date(timeIntervalSince1970: Double(seconds)),
            randomHex: randomHex,
            counter: counter
        )
    }

    // MARK: - 解码

    /// 解码 UUID（支持带连字符标准形式与 32 位裸十六进制，大小写不敏感）。
    static func decodeUUID(_ input: String) throws -> DecodedUUID {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let bytes = try parseUUIDBytes(trimmed)
        let normalized = formatUUID(bytes)
        let raw = colonHex(bytes)
        let version = Int(bytes[6] >> 4)
        let variant = variantDescription(bytes[8])

        var timestampMilliseconds: Int64?
        var timestamp: Date?
        var clockSequence: Int?
        var node: String?

        if version == 1 {
            let timeLow = (UInt32(bytes[0]) << 24)
                | (UInt32(bytes[1]) << 16)
                | (UInt32(bytes[2]) << 8)
                | UInt32(bytes[3])
            let timeMid = (UInt16(bytes[4]) << 8) | UInt16(bytes[5])
            let timeHi = ((UInt16(bytes[6]) & 0x0F) << 8) | UInt16(bytes[7])
            let ticks = (UInt64(timeHi) << 48) | (UInt64(timeMid) << 32) | UInt64(timeLow)
            let millis = Int64(ticks / 10_000) - uuidEpochOffsetMilliseconds
            timestampMilliseconds = millis
            timestamp = Date(timeIntervalSince1970: Double(millis) / 1000)
            clockSequence = Int(((UInt16(bytes[8]) & 0x3F) << 8) | UInt16(bytes[9]))
            node = colonHex(Array(bytes[10..<16]))
        }

        return DecodedUUID(
            normalized: normalized,
            raw: raw,
            version: version,
            versionDescription: versionDescription(version),
            variant: variant,
            timestampMilliseconds: timestampMilliseconds,
            timestamp: timestamp,
            clockSequence: clockSequence,
            node: node
        )
    }

    /// 自动识别输入是 UUID、ULID 还是 ObjectID 并解码。
    static func decode(_ input: String) throws -> DecodedIdentifier {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw UUIDToolError.emptyInput }
        if let uuid = try? decodeUUID(trimmed) {
            return .uuid(uuid)
        }
        if trimmed.count == 24, let objectID = try? decodeObjectID(trimmed) {
            return .objectID(objectID)
        }
        if let ulid = try? decodeULID(trimmed) {
            return .ulid(ulid)
        }
        throw UUIDToolError.invalidInput(trimmed)
    }

    // MARK: - 内部工具

    /// 向下取整到毫秒；先在 Double 上判断范围，避免转 Int64 时崩溃。
    private static func unixMilliseconds(_ date: Date) throws -> Int64 {
        let value = (date.timeIntervalSince1970 * 1000).rounded(.down)
        guard value.magnitude <= Double(maxTimestampMilliseconds) else {
            throw UUIDToolError.timestampOutOfRange
        }
        return Int64(value)
    }

    private static func parseUUIDBytes(_ input: String) throws -> [UInt8] {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw UUIDToolError.emptyInput }
        var text = trimmed
        if text.hasPrefix("{") && text.hasSuffix("}") {
            text = String(text.dropFirst().dropLast())
        }
        if text.contains("-") {
            let chars = Array(text)
            guard chars.count == 36,
                  chars[8] == "-", chars[13] == "-", chars[18] == "-", chars[23] == "-" else {
                throw UUIDToolError.invalidUUID(trimmed)
            }
        }
        let stripped = text.replacingOccurrences(of: "-", with: "")
        guard stripped.count == 32, let bytes = hexBytes(from: stripped), bytes.count == 16 else {
            throw UUIDToolError.invalidUUID(trimmed)
        }
        return bytes
    }

    private static func formatUUID(_ bytes: [UInt8]) -> String {
        let hex = hexString(bytes)
        let chars = Array(hex)
        var result = ""
        result.reserveCapacity(36)
        for (index, ch) in chars.enumerated() {
            if index == 8 || index == 12 || index == 16 || index == 20 {
                result.append("-")
            }
            result.append(ch)
        }
        return result
    }

    private static func colonHex(_ bytes: [UInt8]) -> String {
        bytes.map { byte in
            String([lowercaseHexDigits[Int(byte >> 4)], lowercaseHexDigits[Int(byte & 0x0F)]])
        }.joined(separator: ":")
    }

    private static func hexString(_ bytes: [UInt8]) -> String {
        var result = ""
        result.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            result.append(lowercaseHexDigits[Int(byte >> 4)])
            result.append(lowercaseHexDigits[Int(byte & 0x0F)])
        }
        return result
    }

    private static func hexBytes(from text: String) -> [UInt8]? {
        let chars = Array(text)
        guard chars.count % 2 == 0 else { return nil }
        var result: [UInt8] = []
        result.reserveCapacity(chars.count / 2)
        var index = 0
        while index < chars.count {
            guard let high = hexValue(of: chars[index]),
                  let low = hexValue(of: chars[index + 1]) else {
                return nil
            }
            result.append((high << 4) | low)
            index += 2
        }
        return result
    }

    private static func hexValue(of character: Character) -> UInt8? {
        // 带组合附加符的字符 asciiValue 为 nil
        guard let byte = character.asciiValue else { return nil }
        switch byte {
        case 48...57: return byte - 48
        case 65...70: return byte - 55
        case 97...102: return byte - 87
        default: return nil
        }
    }

    private static func crockfordValue(of character: Character) -> UInt8? {
        let upper = Character(character.uppercased())
        if let index = base32Alphabet.firstIndex(of: upper) {
            return UInt8(index)
        }
        // Crockford 规范中 I/L 视作 1，O 视作 0。
        if upper == "I" || upper == "L" { return 1 }
        if upper == "O" { return 0 }
        return nil
    }

    private static func base32Encode(_ bytes: [UInt8]) -> String {
        var result: [Character] = []
        result.reserveCapacity((bytes.count * 8 + 4) / 5)
        let padding = (5 - (bytes.count * 8) % 5) % 5
        var buffer: UInt64 = 0
        var bitCount = padding
        for byte in bytes {
            buffer = (buffer << 8) | UInt64(byte)
            bitCount += 8
            while bitCount >= 5 {
                bitCount -= 5
                let index = Int((buffer >> UInt64(bitCount)) & 31)
                result.append(base32Alphabet[index])
                buffer &= bitCount == 0 ? 0 : ((1 << UInt64(bitCount)) - 1)
            }
        }
        if bitCount > 0 {
            result.append(base32Alphabet[Int((buffer << UInt64(5 - bitCount)) & 31)])
        }
        return String(result)
    }

    private static func powerOfTwoMask(for count: Int) -> Int {
        guard count > 1 else { return 0 }
        var mask = 1
        while mask < count - 1 {
            mask = (mask << 1) | 1
        }
        return mask
    }

    private static func versionDescription(_ version: Int) -> String {
        switch version {
        case 1: return "1 (time and node based)"
        case 2: return "2 (DCE security)"
        case 3: return "3 (name based, MD5 hashed)"
        case 4: return "4 (random)"
        case 5: return "5 (name based, SHA-1 hashed)"
        default: return "\(version) (unknown)"
        }
    }

    private static func variantDescription(_ byte: UInt8) -> String {
        if byte & 0x80 == 0 {
            return "Reserved (NCS backward compatible)"
        } else if byte & 0xC0 == 0x80 {
            return "Standard (DCE 1.1, ISO/IEC 11578:1996)"
        } else if byte & 0xE0 == 0xC0 {
            return "Reserved (Microsoft GUID)"
        } else {
            return "Reserved (future use)"
        }
    }
}
