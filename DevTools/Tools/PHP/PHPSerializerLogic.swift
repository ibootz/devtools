import Foundation

/// JSON 数据序列化为 PHP `serialize()` 字符串。
/// 支持 N; b:; i:; d:; s:<字节长度>:"..."; a:<个数>:{...} 与 O:<类名长度>:"类名":<属性个数>:{...}：
/// - JSON 数组 → `a:n:{i:0;...}`（整数下标列表）；
/// - JSON 对象 → 默认 `a:n:{s:...;...}` 关联数组；开启 objectsAsStdClass 后输出 `O:...` stdClass 对象；
/// - 字符串长度一律按 UTF-8 字节数计算，内容原样写入（PHP serialize 不对引号做转义）；
/// - 整数字面量写入 `i:`，超出 Int64 或带小数点/指数的写入 `d:`。
enum PHPSerializerLogic {
    struct Options: Equatable {
        var objectsAsStdClass: Bool
        var className: String

        init(objectsAsStdClass: Bool = false, className: String = "stdClass") {
            self.objectsAsStdClass = objectsAsStdClass
            self.className = className
        }
    }

    enum SerializeError: LocalizedError, Equatable {
        case invalidNumber(String)
        case invalidClassName(String)

        var errorDescription: String? {
            switch self {
            case .invalidNumber(let raw):
                return "无法序列化的数字：\(raw)"
            case .invalidClassName(let name):
                return "无效的类名：'\(name)'"
            }
        }
    }

    static func serialize(_ json: String, options: Options = Options()) throws -> String {
        let value = try JSONDocument.parse(json, duplicateKeys: .lastWins)
        return try serialize(value, options: options)
    }

    static func serialize(_ value: JSONValue, options: Options = Options()) throws -> String {
        switch value {
        case .null:
            return "N;"
        case .bool(let flag):
            return flag ? "b:1;" : "b:0;"
        case .number(let raw):
            return try serializeNumber(raw)
        case .string(let text):
            return "s:\(text.utf8.count):\"\(text)\";"
        case .array(let items):
            var output = "a:\(items.count):{"
            for (index, item) in items.enumerated() {
                output += "i:\(index);"
                output += try serialize(item, options: options)
            }
            output += "}"
            return output
        case .object(let members):
            var output: String
            if options.objectsAsStdClass {
                let name = options.className
                guard !name.isEmpty, !name.contains("\0") else {
                    throw SerializeError.invalidClassName(name)
                }
                output = "O:\(name.utf8.count):\"\(name)\":\(members.count):{"
            } else {
                output = "a:\(members.count):{"
            }
            for member in members {
                output += "s:\(member.key.utf8.count):\"\(member.key)\";"
                output += try serialize(member.value, options: options)
            }
            output += "}"
            return output
        }
    }

    static func serializeNumber(_ raw: String) throws -> String {
        let isIntegerLiteral = !raw.contains(".") && !raw.contains("e") && !raw.contains("E")
        if isIntegerLiteral, let intValue = Int64(raw) {
            return "i:\(intValue);"
        }
        guard let doubleValue = Double(raw), doubleValue.isFinite else {
            throw SerializeError.invalidNumber(raw)
        }
        return "d:\(String(doubleValue));"
    }
}
