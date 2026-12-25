import Foundation

// MARK: - JSON 值

indirect enum QuickTypeJSONValue {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([QuickTypeJSONValue])
    case object([QuickTypeJSONMember])
}

struct QuickTypeJSONMember {
    let key: String
    let value: QuickTypeJSONValue
}

// MARK: - JSON 解析

struct QuickTypeJSONParser {
    private let units: [UInt16]
    private var index: Int = 0

    init(_ text: String) {
        self.units = Array(text.utf16)
    }

    mutating func parse() throws -> QuickTypeJSONValue {
        skipWhitespace()
        guard index < units.count else { throw invalid("输入为空") }
        let value = try parseValue()
        skipWhitespace()
        guard index == units.count else { throw invalid("JSON 值之后存在多余内容") }
        return value
    }

    private func invalid(_ detail: String) -> QuickTypeError {
        .invalidJSON("\(detail)（位置 \(index)）")
    }

    private mutating func skipWhitespace() {
        while index < units.count {
            switch units[index] {
            case 0x20, 0x09, 0x0A, 0x0D:
                index += 1
            default:
                return
            }
        }
    }

    private mutating func parseValue() throws -> QuickTypeJSONValue {
        skipWhitespace()
        guard index < units.count else { throw invalid("意外的输入结尾") }
        switch units[index] {
        case 0x7B:
            return try parseObject()
        case 0x5B:
            return try parseArray()
        case 0x22:
            return .string(try parseString())
        case 0x74:
            try expectLiteral("true")
            return .bool(true)
        case 0x66:
            try expectLiteral("false")
            return .bool(false)
        case 0x6E:
            try expectLiteral("null")
            return .null
        case 0x2D, 0x30...0x39:
            return try parseNumber()
        default:
            throw invalid("意外的字符")
        }
    }

    private mutating func expectLiteral(_ literal: String) throws {
        let expected = Array(literal.utf16)
        guard index + expected.count <= units.count else { throw invalid("非法字面量") }
        for (offset, unit) in expected.enumerated() where units[index + offset] != unit {
            throw invalid("非法字面量")
        }
        index += expected.count
    }

    private mutating func parseObject() throws -> QuickTypeJSONValue {
        index += 1
        skipWhitespace()
        var members: [QuickTypeJSONMember] = []
        if index < units.count, units[index] == 0x7D {
            index += 1
            return .object(members)
        }
        while true {
            skipWhitespace()
            guard index < units.count, units[index] == 0x22 else {
                throw invalid("对象的键必须为字符串")
            }
            let key = try parseString()
            skipWhitespace()
            guard index < units.count, units[index] == 0x3A else {
                throw invalid("缺少冒号")
            }
            index += 1
            let value = try parseValue()
            members.append(QuickTypeJSONMember(key: key, value: value))
            skipWhitespace()
            guard index < units.count else { throw invalid("对象未闭合") }
            if units[index] == 0x2C {
                index += 1
                continue
            }
            if units[index] == 0x7D {
                index += 1
                break
            }
            throw invalid("对象中缺少逗号或右花括号")
        }
        return .object(members)
    }

    private mutating func parseArray() throws -> QuickTypeJSONValue {
        index += 1
        skipWhitespace()
        var elements: [QuickTypeJSONValue] = []
        if index < units.count, units[index] == 0x5D {
            index += 1
            return .array(elements)
        }
        while true {
            elements.append(try parseValue())
            skipWhitespace()
            guard index < units.count else { throw invalid("数组未闭合") }
            if units[index] == 0x2C {
                index += 1
                continue
            }
            if units[index] == 0x5D {
                index += 1
                break
            }
            throw invalid("数组中缺少逗号或右方括号")
        }
        return .array(elements)
    }

    private mutating func parseString() throws -> String {
        index += 1
        var buffer: [UInt16] = []
        while index < units.count {
            let unit = units[index]
            if unit == 0x22 {
                index += 1
                return String(decoding: buffer, as: UTF16.self)
            }
            if unit == 0x5C {
                index += 1
                guard index < units.count else { throw invalid("字符串转义未完成") }
                let escape = units[index]
                index += 1
                switch escape {
                case 0x22: buffer.append(0x22)
                case 0x5C: buffer.append(0x5C)
                case 0x2F: buffer.append(0x2F)
                case 0x62: buffer.append(0x08)
                case 0x66: buffer.append(0x0C)
                case 0x6E: buffer.append(0x0A)
                case 0x72: buffer.append(0x0D)
                case 0x74: buffer.append(0x09)
                case 0x75:
                    guard let code = parseHex4() else { throw invalid("非法的 \\u 转义") }
                    buffer.append(UInt16(code))
                default:
                    throw invalid("非法的字符串转义")
                }
                continue
            }
            if unit < 0x20 { throw invalid("字符串中包含未转义的控制字符") }
            buffer.append(unit)
            index += 1
        }
        throw invalid("字符串未闭合")
    }

    private mutating func parseHex4() -> UInt32? {
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard index < units.count else { return nil }
            let unit = units[index]
            let digit: UInt32
            switch unit {
            case 0x30...0x39: digit = UInt32(unit - 0x30)
            case 0x41...0x46: digit = UInt32(unit - 0x41 + 10)
            case 0x61...0x66: digit = UInt32(unit - 0x61 + 10)
            default: return nil
            }
            value = value * 16 + digit
            index += 1
        }
        return value
    }

    private mutating func parseNumber() throws -> QuickTypeJSONValue {
        let start = index
        var isDouble = false
        if index < units.count, units[index] == 0x2D { index += 1 }
        guard index < units.count else { throw invalid("非法数字") }
        if units[index] == 0x30 {
            index += 1
        } else if units[index] >= 0x31 && units[index] <= 0x39 {
            while index < units.count, units[index] >= 0x30, units[index] <= 0x39 { index += 1 }
        } else {
            throw invalid("非法数字")
        }
        if index < units.count, units[index] == 0x2E {
            isDouble = true
            index += 1
            guard index < units.count, units[index] >= 0x30, units[index] <= 0x39 else {
                throw invalid("非法数字")
            }
            while index < units.count, units[index] >= 0x30, units[index] <= 0x39 { index += 1 }
        }
        if index < units.count, units[index] == 0x65 || units[index] == 0x45 {
            isDouble = true
            index += 1
            if index < units.count, units[index] == 0x2B || units[index] == 0x2D { index += 1 }
            guard index < units.count, units[index] >= 0x30, units[index] <= 0x39 else {
                throw invalid("非法数字")
            }
            while index < units.count, units[index] >= 0x30, units[index] <= 0x39 { index += 1 }
        }
        let text = String(decoding: units[start..<index], as: UTF16.self)
        if !isDouble, let intValue = Int(text) {
            return .int(intValue)
        }
        guard let doubleValue = Double(text) else { throw invalid("非法数字") }
        return .double(doubleValue)
    }
}

// MARK: - 推断出的类型

indirect enum QuickTypeInferredType: Equatable {
    case null
    case bool
    case int
    case double
    case string
    case any
    case array(QuickTypeInferredType)
    case object([QuickTypeInferredField])
    case union([QuickTypeInferredType])
}

struct QuickTypeInferredField: Equatable {
    let name: String
    var type: QuickTypeInferredType
    var optional: Bool
}

// MARK: - 推断、合并与命名

enum QuickTypeModel {

    static func infer(_ value: QuickTypeJSONValue) -> QuickTypeInferredType {
        switch value {
        case .null:
            return .null
        case .bool:
            return .bool
        case .int:
            return .int
        case .double:
            return .double
        case .string:
            return .string
        case .array(let elements):
            guard var result = elements.first.map(infer) else { return .array(.any) }
            for element in elements.dropFirst() {
                result = merge(result, infer(element))
            }
            return .array(result)
        case .object(let members):
            var fields: [QuickTypeInferredField] = []
            for member in members {
                let type = infer(member.value)
                if let index = fields.firstIndex(where: { $0.name == member.key }) {
                    fields[index].type = merge(fields[index].type, type)
                } else {
                    fields.append(QuickTypeInferredField(name: member.key, type: type, optional: false))
                }
            }
            return .object(fields)
        }
    }

    static func merge(_ a: QuickTypeInferredType, _ b: QuickTypeInferredType) -> QuickTypeInferredType {
        if a == b { return a }
        if a == .any || b == .any { return .any }
        switch (a, b) {
        case (.int, .double), (.double, .int):
            return .double
        case (.array(let lhs), .array(let rhs)):
            return .array(merge(lhs, rhs))
        case (.object(let lhs), .object(let rhs)):
            return .object(mergeFields(lhs, rhs))
        default:
            return normalizeUnion([a, b])
        }
    }

    private static func mergeFields(_ a: [QuickTypeInferredField], _ b: [QuickTypeInferredField]) -> [QuickTypeInferredField] {
        var result: [QuickTypeInferredField] = []
        for field in a {
            if let other = b.first(where: { $0.name == field.name }) {
                result.append(QuickTypeInferredField(name: field.name, type: merge(field.type, other.type), optional: field.optional || other.optional))
            } else {
                result.append(QuickTypeInferredField(name: field.name, type: field.type, optional: true))
            }
        }
        for field in b where !a.contains(where: { $0.name == field.name }) {
            result.append(QuickTypeInferredField(name: field.name, type: field.type, optional: true))
        }
        return result
    }

    private static func unionRank(_ type: QuickTypeInferredType) -> Int {
        switch type {
        case .bool: return 0
        case .int: return 1
        case .double: return 2
        case .string: return 3
        case .array: return 4
        case .object: return 5
        case .null: return 6
        case .union: return 7
        case .any: return 8
        }
    }

    static func normalizeUnion(_ types: [QuickTypeInferredType]) -> QuickTypeInferredType {
        var flat: [QuickTypeInferredType] = []
        for type in types {
            if case .union(let members) = type {
                flat.append(contentsOf: members)
            } else {
                flat.append(type)
            }
        }
        if flat.contains(.any) { return .any }
        var unique: [QuickTypeInferredType] = []
        for type in flat where !unique.contains(type) {
            unique.append(type)
        }
        if unique.contains(.double) {
            unique.removeAll { $0 == .int }
        }
        var objects: [QuickTypeInferredType] = []
        var arrays: [QuickTypeInferredType] = []
        var others: [QuickTypeInferredType] = []
        for type in unique {
            switch type {
            case .object: objects.append(type)
            case .array: arrays.append(type)
            default: others.append(type)
            }
        }
        if objects.count > 1 {
            var merged = objects[0]
            for object in objects.dropFirst() { merged = merge(merged, object) }
            others.append(merged)
        } else if let object = objects.first {
            others.append(object)
        }
        if arrays.count > 1 {
            var merged = arrays[0]
            for array in arrays.dropFirst() { merged = merge(merged, array) }
            others.append(merged)
        } else if let array = arrays.first {
            others.append(array)
        }
        if others.isEmpty { return .any }
        if others.count == 1 { return others[0] }
        return .union(others.sorted { unionRank($0) < unionRank($1) })
    }

    static func stripNull(_ type: QuickTypeInferredType) -> (type: QuickTypeInferredType, nullable: Bool) {
        switch type {
        case .null:
            return (.null, true)
        case .union(let members):
            let nonNull = members.filter { $0 != .null }
            let nullable = nonNull.count != members.count
            if nonNull.isEmpty { return (.any, true) }
            if nonNull.count == 1 { return (nonNull[0], nullable) }
            return (.union(nonNull), nullable)
        default:
            return (type, false)
        }
    }

    static func isObjectType(_ type: QuickTypeInferredType) -> Bool {
        if case .object = type { return true }
        return false
    }

    // MARK: 命名

    static func splitWords(_ raw: String) -> [String] {
        var words: [String] = []
        var current = ""
        let characters = Array(raw)
        for (index, character) in characters.enumerated() {
            if !character.isLetter && !character.isNumber {
                if !current.isEmpty {
                    words.append(current)
                    current = ""
                }
                continue
            }
            if character.isUppercase {
                let previous = index > 0 ? characters[index - 1] : Character(" ")
                let next = index + 1 < characters.count ? characters[index + 1] : Character(" ")
                let previousIsLowerOrDigit = previous.isLowercase || previous.isNumber
                let acronymBoundary = previous.isUppercase && next.isLowercase
                if !current.isEmpty && (previousIsLowerOrDigit || acronymBoundary) {
                    words.append(current)
                    current = ""
                }
            }
            current.append(character)
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    private static func capitalizedWord(_ word: String) -> String {
        let normalized: String
        if word == word.uppercased() && word != word.lowercased() {
            normalized = word.lowercased()
        } else {
            normalized = word
        }
        return String(normalized.prefix(1)).uppercased() + String(normalized.dropFirst())
    }

    private static func lowercaseFirstWord(_ word: String) -> String {
        let normalized: String
        if word == word.uppercased() && word != word.lowercased() {
            normalized = word.lowercased()
        } else {
            normalized = word
        }
        return String(normalized.prefix(1)).lowercased() + String(normalized.dropFirst())
    }

    static func pascalCase(_ raw: String) -> String {
        let words = splitWords(raw)
        guard !words.isEmpty else { return "" }
        var result = words.map { capitalizedWord($0) }.joined()
        if let first = result.first, first.isNumber {
            result = "Type" + result
        }
        return result
    }

    static func camelCase(_ raw: String) -> String {
        let words = splitWords(raw)
        guard let first = words.first else { return "" }
        var result = lowercaseFirstWord(first)
        for word in words.dropFirst() {
            result += capitalizedWord(word)
        }
        return result
    }

    static func snakeCase(_ raw: String) -> String {
        splitWords(raw).map { $0.lowercased() }.joined(separator: "_")
    }

    static func sanitizedTypeName(_ raw: String) -> String {
        let name = pascalCase(raw)
        return name.isEmpty ? "Type" : name
    }

    static let swiftKeywords: Set<String> = [
        "associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import",
        "init", "inout", "internal", "let", "open", "operator", "private", "protocol", "public",
        "rethrows", "static", "struct", "subscript", "typealias", "var",
        "break", "case", "continue", "default", "defer", "do", "else", "fallthrough", "for",
        "guard", "if", "in", "repeat", "return", "switch", "where", "while",
        "as", "catch", "false", "is", "nil", "super", "self", "throw", "throws", "true", "try",
        "_", "any", "some",
    ]

    static let pythonKeywords: Set<String> = [
        "False", "None", "True", "and", "as", "assert", "async", "await", "break", "class",
        "continue", "def", "del", "elif", "else", "except", "finally", "for", "from", "global",
        "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass", "raise", "return",
        "try", "while", "with", "yield",
    ]

    static func swiftPropertyName(_ key: String, used: inout Set<String>) -> String {
        var name = camelCase(key)
        if name.isEmpty { name = "field" }
        if let first = name.first, first.isNumber { name = "_" + name }
        if swiftKeywords.contains(name) { name += "_" }
        var candidate = name
        var suffix = 2
        while used.contains(candidate) {
            candidate = "\(name)\(suffix)"
            suffix += 1
        }
        used.insert(candidate)
        return candidate
    }

    static func goFieldName(_ key: String, used: inout Set<String>) -> String {
        var name = pascalCase(key)
        if name.isEmpty { name = "Field" }
        var candidate = name
        var suffix = 2
        while used.contains(candidate) {
            candidate = "\(name)\(suffix)"
            suffix += 1
        }
        used.insert(candidate)
        return candidate
    }

    static func pythonFieldName(_ key: String, used: inout Set<String>) -> String {
        var name = snakeCase(key)
        if name.isEmpty { name = "field" }
        if let first = name.first, first.isNumber { name = "_" + name }
        if pythonKeywords.contains(name) { name += "_" }
        var candidate = name
        var suffix = 2
        while used.contains(candidate) {
            candidate = "\(name)_\(suffix)"
            suffix += 1
        }
        used.insert(candidate)
        return candidate
    }
}

// MARK: - 类型注册表

final class QuickTypeRegistry {
    struct Declaration {
        let name: String
        let fields: [QuickTypeInferredField]
    }

    private(set) var declarations: [Declaration] = []
    private var shapes: [(type: QuickTypeInferredType, name: String)] = []
    private var usedNames: Set<String> = []
    private let rootName: String

    init(rootName: String, language: QuickTypeLanguage) {
        self.rootName = rootName
        usedNames.formUnion(Self.reservedNames(for: language))
    }

    private static func reservedNames(for language: QuickTypeLanguage) -> [String] {
        switch language {
        case .swift:
            return ["String", "Int", "Double", "Bool", "Any", "AnyCodable", "Codable", "Data", "Date", "URL", "Error", "Array", "Dictionary", "Optional", "Character", "Float"]
        case .python:
            return ["Any", "List", "Optional", "Union", "Dict", "Set", "Tuple", "Callable", "Iterable", "Iterator", "Sequence", "Mapping"]
        case .go, .typescript:
            return []
        }
    }

    func name(for type: QuickTypeInferredType) -> String? {
        shapes.first(where: { $0.type == type })?.name
    }

    func build(root: QuickTypeInferredType) {
        switch root {
        case .object:
            registerObject(root, preferred: rootName, force: true, parent: nil)
        case .array(let element):
            registerNested(element, preferred: rootName + "Element", parent: nil)
        case .union(let members):
            for member in members where member != .null {
                registerNested(member, preferred: rootName + "Element", parent: nil)
            }
        default:
            break
        }
    }

    private func registerNested(_ type: QuickTypeInferredType, preferred: String, parent: String?) {
        switch type {
        case .object:
            registerObject(type, preferred: preferred, force: false, parent: parent)
        case .array(let element):
            registerNested(element, preferred: singularize(preferred), parent: parent)
        case .union(let members):
            for member in members where member != .null {
                registerNested(member, preferred: preferred, parent: parent)
            }
        default:
            break
        }
    }

    private func registerObject(_ type: QuickTypeInferredType, preferred: String, force: Bool, parent: String?) {
        if shapes.contains(where: { $0.type == type }) { return }
        guard case .object(let fields) = type else { return }
        let name: String
        if force {
            name = preferred
            usedNames.insert(name)
        } else {
            name = uniqueTypeName(preferred: preferred, parent: parent)
        }
        shapes.append((type: type, name: name))
        declarations.append(Declaration(name: name, fields: fields))
        for field in fields {
            let childPreferred = QuickTypeModel.pascalCase(field.name)
            registerNested(field.type, preferred: childPreferred.isEmpty ? "Value" : childPreferred, parent: name)
        }
    }

    private func uniqueTypeName(preferred: String, parent: String?) -> String {
        let base = QuickTypeModel.sanitizedTypeName(preferred)
        var candidate = base
        if usedNames.contains(candidate) {
            if let parent, !parent.isEmpty {
                let prefixed = QuickTypeModel.sanitizedTypeName(parent + base)
                if !usedNames.contains(prefixed) {
                    candidate = prefixed
                }
            }
            if usedNames.contains(candidate) {
                var suffix = 2
                while usedNames.contains("\(base)\(suffix)") { suffix += 1 }
                candidate = "\(base)\(suffix)"
            }
        }
        usedNames.insert(candidate)
        return candidate
    }

    private func singularize(_ name: String) -> String {
        let lower = name.lowercased()
        if let irregular = Self.singularIrregulars[lower] { return irregular }
        if lower.hasSuffix("ies"), name.count > 3 {
            return String(name.dropLast(3)) + "y"
        }
        if lower.hasSuffix("sses") || lower.hasSuffix("xes") || lower.hasSuffix("zes") || lower.hasSuffix("ches") || lower.hasSuffix("shes") {
            return String(name.dropLast(2))
        }
        if lower.hasSuffix("s") && !lower.hasSuffix("ss") && !lower.hasSuffix("us") && !lower.hasSuffix("is") && name.count > 1 {
            return String(name.dropLast())
        }
        return name
    }

    private static let singularIrregulars: [String: String] = [
        "children": "Child",
        "people": "Person",
        "statuses": "Status",
    ]
}
