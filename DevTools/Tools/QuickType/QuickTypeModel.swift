import Foundation

// MARK: - 推断出的类型

indirect enum QuickTypeInferredType: Hashable {
    case null
    case bool
    case int
    case double
    case string
    /// 没有任何样本可供推断，例如空数组的元素。
    case any
    case array(QuickTypeInferredType)
    /// 关联值是 `QuickTypeSchema.shapes` 的下标；字段完全相同的对象共用一个下标。
    case object(Int)
    case union([QuickTypeInferredType])
}

struct QuickTypeInferredField: Hashable {
    let name: String
    let type: QuickTypeInferredType
    let optional: Bool
}

struct QuickTypeSchema {
    let root: QuickTypeInferredType
    let shapes: [[QuickTypeInferredField]]
}

// MARK: - 推断

/// 同一位置上见过的全部样本。先把样本全部登记，再一次得出类型，
/// 耗时与 JSON 大小成正比，不必反复合并、比较整棵类型树。
private final class QuickTypeEvidence {
    private struct Field {
        let name: String
        let evidence: QuickTypeEvidence
        var objectCount: Int
        /// 最近一次出现在第几个对象里；同一对象内的重复键只计一次。
        var lastObject: Int
    }

    private var hasNull = false
    private var hasBool = false
    private var hasInt = false
    private var hasDouble = false
    private var hasString = false
    private var element: QuickTypeEvidence?
    private var objectCount = 0
    private var fields: [Field] = []
    private var positions: [String: Int] = [:]

    func observe(_ value: JSONValue) {
        switch value {
        case .null:
            hasNull = true
        case .bool:
            hasBool = true
        case .number(let text):
            // 带小数点或指数、以及超出 Int 范围的整数都按 double 处理。
            if Int(text) == nil { hasDouble = true } else { hasInt = true }
        case .string:
            hasString = true
        case .array(let items):
            let element = self.element ?? QuickTypeEvidence()
            self.element = element
            for item in items { element.observe(item) }
        case .object(let members):
            objectCount += 1
            for member in members { observe(member) }
        }
    }

    private func observe(_ member: JSONMember) {
        let position = positions[member.key] ?? fields.count
        if position == fields.count {
            positions[member.key] = position
            fields.append(Field(name: member.key, evidence: QuickTypeEvidence(), objectCount: 0, lastObject: 0))
        }
        if fields[position].lastObject != objectCount {
            fields[position].lastObject = objectCount
            fields[position].objectCount += 1
        }
        fields[position].evidence.observe(member.value)
    }

    func resolve(into shapes: inout QuickTypeShapeTable) -> QuickTypeInferredType {
        var types: [QuickTypeInferredType] = []
        if hasBool { types.append(.bool) }
        if hasDouble { types.append(.double) } else if hasInt { types.append(.int) }
        if hasString { types.append(.string) }
        if let element { types.append(.array(element.resolve(into: &shapes))) }
        if objectCount > 0 {
            var resolved: [QuickTypeInferredField] = []
            resolved.reserveCapacity(fields.count)
            for field in fields {
                resolved.append(QuickTypeInferredField(
                    name: field.name,
                    type: field.evidence.resolve(into: &shapes),
                    optional: field.objectCount < objectCount
                ))
            }
            types.append(.object(shapes.index(of: resolved)))
        }
        if hasNull { types.append(.null) }
        switch types.count {
        case 0: return .any
        case 1: return types[0]
        default: return .union(types)
        }
    }
}

private struct QuickTypeShapeTable {
    private(set) var shapes: [[QuickTypeInferredField]] = []
    private var indices: [[QuickTypeInferredField]: Int] = [:]

    mutating func index(of shape: [QuickTypeInferredField]) -> Int {
        if let index = indices[shape] { return index }
        let index = shapes.count
        indices[shape] = index
        shapes.append(shape)
        return index
    }
}

enum QuickTypeModel {

    static func infer(_ value: JSONValue) -> QuickTypeSchema {
        let evidence = QuickTypeEvidence()
        evidence.observe(value)
        var table = QuickTypeShapeTable()
        let root = evidence.resolve(into: &table)
        return QuickTypeSchema(root: root, shapes: table.shapes)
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

    /// 可以出现在标识符里的字母与数字。排除 `²`、`①` 这类数字：Python、Go、TypeScript 都不接受。
    static func isNameScalar(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        guard properties.isIDContinue else { return false }
        switch properties.generalCategory {
        case .connectorPunctuation, .otherPunctuation, .otherNumber: return false
        default: return true
        }
    }

    /// Go 的标识符只认字母（L 类）与十进制数字（Nd 类）。
    static func isGoNameScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber:
            return true
        default:
            return false
        }
    }

    static func splitWords(_ raw: String) -> [String] {
        var words: [String] = []
        var current = ""
        let characters = Array(raw.precomposedStringWithCanonicalMapping)
        for (index, character) in characters.enumerated() {
            guard character.isLetter || character.isNumber,
                  let first = character.unicodeScalars.first, isNameScalar(first) else {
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
            // 一个 Character 里可能还带着零宽连接符之类不能进标识符的标量。
            current.unicodeScalars.append(contentsOf: character.unicodeScalars.filter(isNameScalar))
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
        "precedencegroup", "rethrows", "static", "struct", "subscript", "typealias", "var",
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

    static func swiftPropertyName(_ key: String, used: inout QuickTypeNamePool) -> String {
        var name = camelCase(key)
        if name.isEmpty { name = "field" }
        if let first = name.first, first.isNumber { name = "_" + name }
        if swiftKeywords.contains(name) { name += "_" }
        return used.claim(name)
    }

    static func goFieldName(_ key: String, used: inout QuickTypeNamePool) -> String {
        var name = String(String.UnicodeScalarView(pascalCase(key).unicodeScalars.filter(isGoNameScalar)))
        if name.isEmpty { name = "Field" }
        // encoding/json 只处理导出字段，即首字母为大写的字段；中文等没有大小写的文字要加前缀。
        if name.unicodeScalars.first?.properties.generalCategory != .uppercaseLetter { name = "Field" + name }
        return used.claim(name)
    }

    static func pythonFieldName(_ key: String, used: inout QuickTypeNamePool) -> String {
        var name = snakeCase(key)
        if name.isEmpty { name = "field" }
        if let first = name.first, first.isNumber { name = "_" + name }
        if pythonKeywords.contains(name) { name += "_" }
        return used.claim(name, separator: "_")
    }
}

/// 分配互不相同的名字，重名时加最小的可用序号。
struct QuickTypeNamePool {
    private var used: Set<String>
    /// 名字只增不减，所以下次可以从上次的序号接着找。
    private var nextSuffix: [String: Int] = [:]

    init(reserved: Set<String> = []) {
        used = reserved
    }

    func contains(_ name: String) -> Bool { used.contains(name) }

    mutating func insert(_ name: String) { used.insert(name) }

    mutating func claim(_ name: String, separator: String = "") -> String {
        if used.insert(name).inserted { return name }
        var suffix = nextSuffix[name] ?? 2
        while !used.insert("\(name)\(separator)\(suffix)").inserted { suffix += 1 }
        nextSuffix[name] = suffix + 1
        return "\(name)\(separator)\(suffix)"
    }
}

// MARK: - 类型注册表

final class QuickTypeRegistry {
    struct Declaration {
        let name: String
        let fields: [QuickTypeInferredField]
    }

    private(set) var declarations: [Declaration] = []
    private let schema: QuickTypeSchema
    private let language: QuickTypeLanguage
    private var names: [Int: String] = [:]
    private var usedNames: QuickTypeNamePool

    /// `rootName` 须已通过 `reservedNames(for:)` 校验。
    init(schema: QuickTypeSchema, rootName: String, language: QuickTypeLanguage) {
        self.schema = schema
        self.language = language
        usedNames = QuickTypeNamePool(reserved: Self.reservedNames(for: language))
        // 根不是对象时，根名字留给末尾的类型别名，嵌套类型也不能占用。
        usedNames.insert(rootName)
        if case .object(let shape) = schema.root {
            declare(shape, name: rootName)
        } else {
            register(schema.root, preferred: rootName + "Element", parent: nil)
        }
    }

    /// 不能用作类型名的名字：关键字，以及生成的代码要引用的内置类型。
    static func reservedNames(for language: QuickTypeLanguage) -> Set<String> {
        switch language {
        case .swift:
            return QuickTypeModel.swiftKeywords.union([
                "String", "Int", "Double", "Bool", "Any", "AnyCodable", "Codable", "Data", "Date", "URL", "Error",
                "Array", "Dictionary", "Optional", "Character", "Float",
                "Self", "Type", "Protocol", "Encoder", "Decoder", "Encodable", "Decodable", "CodingKey", "CodingKeys",
                "NSNull",
            ])
        case .python:
            return QuickTypeModel.pythonKeywords.union([
                "Any", "List", "Optional", "Union", "Dict", "Set", "Tuple", "Callable", "Iterable", "Iterator",
                "Sequence", "Mapping", "str", "int", "float", "bool", "dataclass", "annotations",
            ])
        case .go:
            return [
                "break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough", "for",
                "func", "go", "goto", "if", "import", "interface", "map", "package", "range", "return", "select",
                "struct", "switch", "type", "var", "bool", "int64", "float64", "string", "init", "main", "_",
            ]
        case .typescript:
            return [
                "any", "bigint", "boolean", "never", "null", "number", "object", "string", "symbol", "undefined",
                "unknown", "void", "break", "case", "catch", "class", "const", "continue", "debugger", "default",
                "delete", "do", "else", "enum", "export", "extends", "false", "finally", "for", "function", "if",
                "import", "in", "instanceof", "new", "return", "super", "switch", "this", "throw", "true", "try",
                "typeof", "var", "while", "with", "implements", "interface", "let", "package", "private",
                "protected", "public", "static", "yield", "await",
            ]
        }
    }

    /// 每种对象形状在初始化时都已登记。
    func name(forShape shape: Int) -> String {
        names[shape]!
    }

    private func register(_ type: QuickTypeInferredType, preferred: String, parent: String?) {
        switch type {
        case .object(let shape):
            guard names[shape] == nil else { return }
            declare(shape, name: uniqueTypeName(preferred: preferred, parent: parent))
        case .array(let element):
            register(element, preferred: singularize(preferred), parent: parent)
        case .union(let members):
            for member in members {
                register(member, preferred: preferred, parent: parent)
            }
        default:
            break
        }
    }

    private func declare(_ shape: Int, name: String) {
        names[shape] = name
        let fields = schema.shapes[shape]
        declarations.append(Declaration(name: name, fields: fields))
        for field in fields {
            let preferred = QuickTypeModel.pascalCase(field.name)
            register(field.type, preferred: preferred.isEmpty ? "Value" : preferred, parent: name)
        }
    }

    private func uniqueTypeName(preferred: String, parent: String?) -> String {
        let base = typeName(preferred)
        if usedNames.contains(base), let parent {
            let prefixed = typeName(parent + base)
            if !usedNames.contains(prefixed) { return usedNames.claim(prefixed) }
        }
        return usedNames.claim(base)
    }

    private func typeName(_ raw: String) -> String {
        let name = QuickTypeModel.sanitizedTypeName(raw)
        guard language == .go else { return name }
        let filtered = String(String.UnicodeScalarView(name.unicodeScalars.filter(QuickTypeModel.isGoNameScalar)))
        return filtered.isEmpty ? "Type" : filtered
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
