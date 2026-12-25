import Foundation

/// PHP 数组键；PHP 按字节比较字符串键。
enum PHPArrayKey: Hashable {
    case int(Int64)
    case string(ExactKey)

    /// PHP 会把规范整数形式的字符串键（如 "0"、"-5"）转成整数键。
    init(normalizing text: String) {
        if let value = Int64(text), String(value) == text {
            self = .int(value)
        } else {
            self = .string(ExactKey(text))
        }
    }

    var text: String {
        switch self {
        case .int(let value): return String(value)
        case .string(let key): return key.text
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
