import Foundation

/// PHP `serialize()` 字符串还原为 JSON 结构。
/// 支持：N; b:; i:; d:; s:<字节长度>:"..."; a:<个数>:{...}; O:<类名长度>:"类名":<属性个数>:{...}。
/// - 字符串按 UTF-8 字节长度精确读取，非合法 UTF-8 报错；
/// - `a:` 的键恰好为 0..<n 的连续整数时输出 JSON 数组，否则输出 JSON 对象（整数键转十进制字符串）；
///   `a:` 中规范整数形式的字符串键（如 "0"）按 PHP 规则视作整数键；
/// - `O:` 输出属性对象；开启 includeClassName 时在对象首位追加 `"__class": "<类名>"`；
/// - 错误信息带偏移，偏移为输入 UTF-8 字节下标（从 0 起）。
enum PHPUnserializerLogic {
    struct Options: Equatable {
        var prettyPrinted: Bool
        var includeClassName: Bool

        init(prettyPrinted: Bool = true, includeClassName: Bool = false) {
            self.prettyPrinted = prettyPrinted
            self.includeClassName = includeClassName
        }
    }

    enum ParseError: LocalizedError, Equatable {
        case emptyInput
        /// offset 为输入 UTF-8 字节偏移（从 0 起）。
        case syntaxError(String, offset: Int)
        case invalidUTF8(offset: Int)
        case nonFiniteNumber(String, offset: Int)

        var errorDescription: String? {
            switch self {
            case .emptyInput:
                return "PHP 序列化字符串为空"
            case .syntaxError(let message, let offset):
                return "PHP 反序列化错误：\(message)（偏移 \(offset)）"
            case .invalidUTF8(let offset):
                return "PHP 反序列化错误：字符串不是合法的 UTF-8（偏移 \(offset)）"
            case .nonFiniteNumber(let raw, let offset):
                return "PHP 反序列化错误：非有限浮点数 '\(raw)' 无法表示为 JSON（偏移 \(offset)）"
            }
        }
    }

    static func convert(_ input: String, options: Options = Options()) throws -> String {
        let value = try parse(input, includeClassName: options.includeClassName)
        return OrderedJSONWriter.serialize(value, pretty: options.prettyPrinted)
    }

    static func parse(_ input: String, includeClassName: Bool = false) throws -> OrderedJSONValue {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ParseError.emptyInput
        }
        var reader = PHPUnserializerReader(bytes: Array(input.utf8), includeClassName: includeClassName)
        reader.skipWhitespace()
        let value = try reader.parseValue()
        reader.skipWhitespace()
        guard reader.isAtEnd else {
            throw ParseError.syntaxError("末尾存在多余内容", offset: reader.position)
        }
        return value
    }
}

// MARK: - 字节级读取器

private enum PHPUnserializerKey: Equatable {
    case int(Int64)
    case string(String)
}

private struct PHPUnserializerReader {
    let bytes: [UInt8]
    var position = 0
    let includeClassName: Bool

    var isAtEnd: Bool { position >= bytes.count }

    init(bytes: [UInt8], includeClassName: Bool) {
        self.bytes = bytes
        self.includeClassName = includeClassName
    }

    mutating func skipWhitespace() {
        while position < bytes.count {
            switch bytes[position] {
            case 0x20, 0x09, 0x0A, 0x0D:
                position += 1
            default:
                return
            }
        }
    }

    func peek() -> UInt8? {
        position < bytes.count ? bytes[position] : nil
    }

    mutating func expect(_ expected: UInt8, _ description: String) throws {
        guard position < bytes.count else {
            throw PHPUnserializerLogic.ParseError.syntaxError(
                "意外的输入结束，期望 \(description)",
                offset: position
            )
        }
        guard bytes[position] == expected else {
            throw PHPUnserializerLogic.ParseError.syntaxError(
                "期望 \(description)，实际是 '\(Self.display(byte: bytes[position]))'",
                offset: position
            )
        }
        position += 1
    }

    // MARK: 值

    mutating func parseValue() throws -> OrderedJSONValue {
        let start = position
        guard let tag = peek() else {
            throw PHPUnserializerLogic.ParseError.syntaxError("意外的输入结束", offset: position)
        }
        switch tag {
        case 0x4E: // N;
            position += 1
            try expect(0x3B, "';'")
            return .null

        case 0x62: // b:0; / b:1;
            position += 1
            try expect(0x3A, "':'")
            let token = try readToken(until: 0x3B)
            try expect(0x3B, "';'")
            switch token {
            case "0": return .bool(false)
            case "1": return .bool(true)
            default:
                throw PHPUnserializerLogic.ParseError.syntaxError("无效的布尔值 '\(token)'", offset: start)
            }

        case 0x69: // i:123;
            position += 1
            try expect(0x3A, "':'")
            let token = try readToken(until: 0x3B)
            try expect(0x3B, "';'")
            guard let value = Int64(token) else {
                throw PHPUnserializerLogic.ParseError.syntaxError("无效的整数 '\(token)'", offset: start)
            }
            return .number(String(value))

        case 0x64: // d:1.5;
            position += 1
            try expect(0x3A, "':'")
            let token = try readToken(until: 0x3B)
            try expect(0x3B, "';'")
            guard let value = Double(token) else {
                throw PHPUnserializerLogic.ParseError.syntaxError("无效的浮点数 '\(token)'", offset: start)
            }
            guard value.isFinite else {
                throw PHPUnserializerLogic.ParseError.nonFiniteNumber(token, offset: start)
            }
            return .number(String(value))

        case 0x73: // s:5:"hello";
            position += 1
            try expect(0x3A, "':'")
            let length = try readLength(what: "字符串长度")
            try expect(0x22, "'\"'")
            let text = try readBytesAsString(count: length)
            try expect(0x22, "'\"'")
            try expect(0x3B, "';'")
            return .string(text)

        case 0x61: // a:2:{...}
            position += 1
            try expect(0x3A, "':'")
            let count = try readLength(what: "数组元素个数")
            try expect(0x7B, "'{'")
            var entries: [(key: PHPUnserializerKey, value: OrderedJSONValue)] = []
            for _ in 0..<count {
                let key = try parseKey(normalizeNumericStrings: true)
                let value = try parseValue()
                if let existing = entries.firstIndex(where: { $0.key == key }) {
                    entries[existing].value = value
                } else {
                    entries.append((key: key, value: value))
                }
            }
            try expect(0x7D, "'}'")
            return resolveArray(entries)

        case 0x4F: // O:8:"stdClass":1:{...}
            position += 1
            try expect(0x3A, "':'")
            let nameLength = try readLength(what: "类名长度")
            try expect(0x22, "'\"'")
            let className = try readBytesAsString(count: nameLength)
            try expect(0x22, "'\"'")
            try expect(0x3A, "':'")
            let count = try readLength(what: "属性个数")
            try expect(0x7B, "'{'")
            var members: [OrderedJSONMember] = []
            if includeClassName {
                members.append(OrderedJSONMember(key: "__class", value: .string(className)))
            }
            for _ in 0..<count {
                let key = try parseKey(normalizeNumericStrings: false)
                let value = try parseValue()
                let keyString: String
                switch key {
                case .int(let intKey): keyString = String(intKey)
                case .string(let stringKey): keyString = stringKey
                }
                if let existing = members.firstIndex(where: { $0.key == keyString }) {
                    members[existing].value = value
                } else {
                    members.append(OrderedJSONMember(key: keyString, value: value))
                }
            }
            try expect(0x7D, "'}'")
            return .object(members)

        default:
            throw PHPUnserializerLogic.ParseError.syntaxError(
                "不支持的序列化类型 '\(Self.display(byte: tag))'",
                offset: start
            )
        }
    }

    // MARK: 键与长度

    mutating func parseKey(normalizeNumericStrings: Bool) throws -> PHPUnserializerKey {
        let start = position
        guard let tag = peek() else {
            throw PHPUnserializerLogic.ParseError.syntaxError("意外的输入结束（期望数组键）", offset: position)
        }
        if tag == 0x7D {
            throw PHPUnserializerLogic.ParseError.syntaxError("元素个数少于声明的个数", offset: position)
        }
        switch tag {
        case 0x69: // i:1;
            position += 1
            try expect(0x3A, "':'")
            let token = try readToken(until: 0x3B)
            try expect(0x3B, "';'")
            guard let value = Int64(token) else {
                throw PHPUnserializerLogic.ParseError.syntaxError("无效的整数键 '\(token)'", offset: start)
            }
            return .int(value)
        case 0x73: // s:1:"a";
            position += 1
            try expect(0x3A, "':'")
            let length = try readLength(what: "字符串长度")
            try expect(0x22, "'\"'")
            let text = try readBytesAsString(count: length)
            try expect(0x22, "'\"'")
            try expect(0x3B, "';'")
            if normalizeNumericStrings, let intValue = Int64(text), String(intValue) == text {
                return .int(intValue)
            }
            return .string(text)
        default:
            throw PHPUnserializerLogic.ParseError.syntaxError("数组键必须是 i 或 s 类型", offset: position)
        }
    }

    /// 读取 `<数字>:`（消费末尾冒号），返回长度/个数。
    mutating func readLength(what: String) throws -> Int {
        let start = position
        var digits = ""
        while let byte = peek(), byte >= 0x30 && byte <= 0x39 {
            digits.append(Character(UnicodeScalar(byte)))
            position += 1
        }
        guard !digits.isEmpty else {
            throw PHPUnserializerLogic.ParseError.syntaxError("无效的\(what)", offset: start)
        }
        try expect(0x3A, "':'")
        guard let value = Int(digits), value >= 0 else {
            throw PHPUnserializerLogic.ParseError.syntaxError("\(what)超出范围", offset: start)
        }
        return value
    }

    mutating func readBytesAsString(count: Int) throws -> String {
        let start = position
        guard count >= 0, count <= bytes.count - position else {
            throw PHPUnserializerLogic.ParseError.syntaxError(
                "字符串长度 \(count) 超出输入范围",
                offset: start
            )
        }
        let slice = bytes[position..<(position + count)]
        guard let text = String(bytes: slice, encoding: .utf8) else {
            throw PHPUnserializerLogic.ParseError.invalidUTF8(offset: start)
        }
        position += count
        return text
    }

    mutating func readToken(until terminator: UInt8) throws -> String {
        let start = position
        var buffer: [UInt8] = []
        while position < bytes.count && bytes[position] != terminator {
            buffer.append(bytes[position])
            position += 1
        }
        guard position < bytes.count else {
            let description = Self.display(byte: terminator)
            throw PHPUnserializerLogic.ParseError.syntaxError("缺少终止符 '\(description)'", offset: start)
        }
        return String(decoding: buffer, as: UTF8.self)
    }

    // MARK: 数组/对象收敛

    func resolveArray(_ entries: [(key: PHPUnserializerKey, value: OrderedJSONValue)]) -> OrderedJSONValue {
        var isList = true
        for (offset, entry) in entries.enumerated() {
            guard case .int(let key) = entry.key, key == Int64(offset) else {
                isList = false
                break
            }
        }
        if isList {
            return .array(entries.map { $0.value })
        }
        var members: [OrderedJSONMember] = []
        for entry in entries {
            let keyString: String
            switch entry.key {
            case .int(let intKey): keyString = String(intKey)
            case .string(let stringKey): keyString = stringKey
            }
            if let existing = members.firstIndex(where: { $0.key == keyString }) {
                members[existing].value = entry.value
            } else {
                members.append(OrderedJSONMember(key: keyString, value: entry.value))
            }
        }
        return .object(members)
    }

    static func display(byte: UInt8) -> String {
        if byte >= 0x20 && byte < 0x7F {
            return String(UnicodeScalar(byte))
        }
        return String(format: "\\x%02x", byte)
    }
}
