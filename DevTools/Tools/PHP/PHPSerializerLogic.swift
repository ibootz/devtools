import Foundation

/// JSON 数据序列化为 PHP `serialize()` 字符串。
/// 支持 N; b:; i:; d:; s:<字节长度>:"..."; a:<个数>:{...} 与 O:<类名长度>:"类名":<属性个数>:{...}：
/// - JSON 数组 → `a:n:{i:0;...}`（整数下标列表）；
/// - JSON 对象 → 默认 `a:n:{s:...;...}` 关联数组，规范整数形式的键（如 "0"）与 PHP 一样写成 `i:`；
///   开启 objectsAsStdClass 后输出 `O:...` stdClass 对象，属性名一律写成 `s:`；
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
        try DeepStack.run {
            try serialize(try JSONDocument.parse(json, duplicateKeys: .lastWins), options: options)
        }
    }

    static func serialize(_ value: JSONValue, options: Options = Options()) throws -> String {
        try DeepStack.run {
            var output = ""
            try append(value, to: &output, options: options)
            return output
        }
    }

    private static func append(_ value: JSONValue, to output: inout String, options: Options) throws {
        switch value {
        case .null:
            output += "N;"
        case .bool(let flag):
            output += flag ? "b:1;" : "b:0;"
        case .number(let raw):
            output += try serializeNumber(raw)
        case .string(let text):
            appendString(text, to: &output)
        case .array(let items):
            output += "a:\(items.count):{"
            for (index, item) in items.enumerated() {
                output += "i:\(index);"
                try append(item, to: &output, options: options)
            }
            output += "}"
        case .object(let members):
            if options.objectsAsStdClass {
                let name = options.className
                guard !name.isEmpty, !name.contains("\0") else {
                    throw SerializeError.invalidClassName(name)
                }
                output += "O:\(name.utf8.count):\"\(name)\":\(members.count):{"
            } else {
                output += "a:\(members.count):{"
            }
            for member in members {
                if !options.objectsAsStdClass, case .int(let key) = PHPArrayKey(normalizing: member.key) {
                    output += "i:\(key);"
                } else {
                    appendString(member.key, to: &output)
                }
                try append(member.value, to: &output, options: options)
            }
            output += "}"
        }
    }

    private static func appendString(_ text: String, to output: inout String) {
        output += "s:\(text.utf8.count):\""
        output += text
        output += "\";"
    }

    static func serializeNumber(_ raw: String) throws -> String {
        let isIntegerLiteral = !raw.contains(".") && !raw.contains("e") && !raw.contains("E")
        if isIntegerLiteral, let intValue = Int64(raw) {
            return "i:\(intValue);"
        }
        guard let doubleValue = Double(raw), doubleValue.isFinite else {
            throw SerializeError.invalidNumber(raw)
        }
        return "d:\(phpText(doubleValue));"
    }

    /// 与 PHP 的 `serialize_precision=-1` 写法一致：取能还原的最短数字，整数值不带小数点，
    /// 小数点位置在 -3...17 之外时用 `1.0E+20` 形式。
    private static func phpText(_ value: Double) -> String {
        let sign = value.sign == .minus ? "-" : ""
        guard value != 0 else { return sign + "0" }
        let parts = String(value.magnitude).split(separator: "e")
        let mantissa = parts[0].split(separator: ".")
        let exponent = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        let allDigits = mantissa.joined()
        let digits = String(allDigits.drop { $0 == "0" }.reversed().drop { $0 == "0" }.reversed())
        /// 值等于 0.digits × 10^point。
        let point = mantissa[0].count + exponent - allDigits.prefix { $0 == "0" }.count

        guard (-3...17).contains(point) else {
            let fraction = digits.count > 1 ? String(digits.dropFirst()) : "0"
            return "\(sign)\(digits.prefix(1)).\(fraction)E\(point > 0 ? "+" : "-")\(abs(point - 1))"
        }
        if point <= 0 { return sign + "0." + String(repeating: "0", count: -point) + digits }
        if digits.count <= point { return sign + digits + String(repeating: "0", count: point - digits.count) }
        return "\(sign)\(digits.prefix(point)).\(digits.dropFirst(point))"
    }
}
