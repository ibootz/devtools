import Foundation

/// PHP 数组键。PHP 按字节比较字符串键，而 Swift 的 `String ==` 会把 NFC 与 NFD 写法视为相等，
/// 所以相等与哈希都按 UTF-8 字节算。
enum PHPArrayKey: Hashable {
    case int(Int64)
    case string(String)

    /// PHP 会把规范整数形式的字符串键（如 "0"、"-5"）转成整数键。
    init(normalizing text: String) {
        if let value = Int64(text), String(value) == text {
            self = .int(value)
        } else {
            self = .string(text)
        }
    }

    var text: String {
        switch self {
        case .int(let value): return String(value)
        case .string(let value): return value
        }
    }

    static func == (lhs: PHPArrayKey, rhs: PHPArrayKey) -> Bool {
        switch (lhs, rhs) {
        case (.int(let left), .int(let right)): return left == right
        case (.string(let left), .string(let right)): return left.utf8.elementsEqual(right.utf8)
        default: return false
        }
    }

    func hash(into hasher: inout Hasher) {
        switch self {
        case .int(let value):
            hasher.combine(value)
        case .string(var value):
            value.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
        }
    }
}

/// 按 PHP 规则收集数组元素：重复键后者覆盖前者，位置仍为首次出现处。
struct PHPArrayBuilder {
    private var members: [JSONMember] = []
    private var positions: [PHPArrayKey: Int] = [:]
    private var isList = true

    mutating func set(_ key: PHPArrayKey, _ value: JSONValue) {
        if let position = positions[key] {
            members[position].value = value
            return
        }
        if key != .int(Int64(members.count)) { isList = false }
        positions[key] = members.count
        members.append(JSONMember(key: key.text, value: value))
    }

    /// 键依次为 0..<n 时是 JSON 数组，否则是 JSON 对象。
    var arrayValue: JSONValue {
        isList ? .array(members.map(\.value)) : objectValue
    }

    var objectValue: JSONValue { .object(members) }
}

enum PHPText {
    /// 与 `JSONDocument.parse` 的嵌套上限一致。
    static let maxDepth = 2000

    /// 不是合法 UTF-8 时返回 nil：非法字节会被解码成 U+FFFD，再编码必与原字节不同。
    static func strictUTF8<Bytes: Collection>(_ bytes: Bytes) -> String? where Bytes.Element == UInt8 {
        let text = String(decoding: bytes, as: UTF8.self)
        return text.utf8.elementsEqual(bytes) ? text : nil
    }
}
