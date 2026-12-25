import Foundation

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

    static func infer(_ value: JSONValue) -> QuickTypeInferredType {
        switch value {
        case .null:
            return .null
        case .bool:
            return .bool
        case .number(let text):
            return numberType(text)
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

    /// 带小数点或指数、以及超出 Int 范围的整数都按 double 处理。
    private static func numberType(_ text: String) -> QuickTypeInferredType {
        Int(text) == nil ? .double : .int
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
