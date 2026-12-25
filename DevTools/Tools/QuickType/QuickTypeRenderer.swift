import Foundation

enum QuickTypeRenderer {

    static func render(root: QuickTypeInferredType, registry: QuickTypeRegistry, rootName: String, language: QuickTypeLanguage) -> String {
        switch language {
        case .typescript:
            return renderTypeScript(root: root, registry: registry, rootName: rootName)
        case .swift:
            return renderSwift(root: root, registry: registry, rootName: rootName)
        case .go:
            return renderGo(root: root, registry: registry, rootName: rootName)
        case .python:
            return renderPython(root: root, registry: registry, rootName: rootName)
        }
    }

    // MARK: TypeScript

    private static func tsType(_ type: QuickTypeInferredType, registry: QuickTypeRegistry) -> String {
        switch type {
        case .null:
            return "null"
        case .bool:
            return "boolean"
        case .int, .double:
            return "number"
        case .string:
            return "string"
        case .any:
            return "unknown"
        case .array(let element):
            let inner = tsType(element, registry: registry)
            if case .union = element {
                return "(\(inner))[]"
            }
            return inner + "[]"
        case .object(let shape):
            return registry.name(forShape: shape)
        case .union(let members):
            return members.map { tsType($0, registry: registry) }.joined(separator: " | ")
        }
    }

    private static func isValidTSIdentifier(_ text: String) -> Bool {
        guard let first = text.unicodeScalars.first else { return false }
        guard first.properties.isIDStart || first == "_" || first == "$" else { return false }
        return text.unicodeScalars.allSatisfy { $0.properties.isIDContinue || $0 == "$" }
    }

    private static func tsQuotedKey(_ key: String) -> String {
        var out = "\""
        for scalar in key.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }

    private static func renderTypeScript(root: QuickTypeInferredType, registry: QuickTypeRegistry, rootName: String) -> String {
        var blocks: [String] = []
        for declaration in registry.declarations {
            var lines: [String] = ["export interface \(declaration.name) {"]
            for field in declaration.fields {
                let key = isValidTSIdentifier(field.name) ? field.name : tsQuotedKey(field.name)
                let (base, nullable) = QuickTypeModel.stripNull(field.type)
                var typeText = tsType(base, registry: registry)
                if nullable && typeText != "null" {
                    typeText += " | null"
                }
                let optionalMark = field.optional ? "?" : ""
                lines.append("    \(key)\(optionalMark): \(typeText);")
            }
            lines.append("}")
            blocks.append(lines.joined(separator: "\n"))
        }
        if !QuickTypeModel.isObjectType(root) {
            let (base, nullable) = QuickTypeModel.stripNull(root)
            var typeText = tsType(base, registry: registry)
            if nullable && typeText != "null" {
                typeText += " | null"
            }
            blocks.append("export type \(rootName) = \(typeText);")
        }
        return blocks.joined(separator: "\n\n")
    }

    // MARK: Swift

    private static func swiftType(_ type: QuickTypeInferredType, registry: QuickTypeRegistry) -> String {
        switch type {
        case .null:
            return "AnyCodable"
        case .bool:
            return "Bool"
        case .int:
            return "Int"
        case .double:
            return "Double"
        case .string:
            return "String"
        case .any:
            return "AnyCodable"
        case .array(let element):
            return "[\(swiftType(element, registry: registry))]"
        case .object(let shape):
            return registry.name(forShape: shape)
        case .union(let members):
            let nonNull = members.filter { $0 != .null }
            let nullable = nonNull.count != members.count
            let inner: String
            if nonNull.count == 1 {
                inner = swiftType(nonNull[0], registry: registry)
            } else {
                inner = "AnyCodable"
            }
            return nullable ? inner + "?" : inner
        }
    }

    private static func swiftFieldType(_ field: QuickTypeInferredField, registry: QuickTypeRegistry) -> String {
        let (base, nullable) = QuickTypeModel.stripNull(field.type)
        var text = swiftType(base, registry: registry)
        if field.optional || nullable {
            text += "?"
        }
        return text
    }

    private static func swiftStringLiteral(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u{%04x}", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }

    private static func renderSwift(root: QuickTypeInferredType, registry: QuickTypeRegistry, rootName: String) -> String {
        var blocks: [String] = []
        for declaration in registry.declarations {
            var lines: [String] = ["struct \(declaration.name): Codable {"]
            var used = QuickTypeNamePool()
            var properties: [(name: String, raw: String, type: String)] = []
            for field in declaration.fields {
                let name = QuickTypeModel.swiftPropertyName(field.name, used: &used)
                let type = swiftFieldType(field, registry: registry)
                properties.append((name: name, raw: field.name, type: type))
            }
            for property in properties {
                lines.append("    let \(property.name): \(property.type)")
            }
            if properties.contains(where: { $0.name != $0.raw }) {
                lines.append("")
                lines.append("    enum CodingKeys: String, CodingKey {")
                for property in properties {
                    if property.name == property.raw {
                        lines.append("        case \(property.name)")
                    } else {
                        lines.append("        case \(property.name) = \(swiftStringLiteral(property.raw))")
                    }
                }
                lines.append("    }")
            }
            lines.append("}")
            blocks.append(lines.joined(separator: "\n"))
        }
        if !QuickTypeModel.isObjectType(root) {
            blocks.append("typealias \(rootName) = \(swiftType(root, registry: registry))")
        }
        var body = blocks.joined(separator: "\n\n")
        if body.contains("AnyCodable") {
            if !body.isEmpty { body += "\n\n" }
            body += anyCodableHelper
        }
        return "import Foundation\n\n" + body
    }

    private static let anyCodableHelper = #"""
    struct AnyCodable: Codable {
        let value: Any

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let int = try? container.decode(Int.self) {
                value = int
            } else if let double = try? container.decode(Double.self) {
                value = double
            } else if let bool = try? container.decode(Bool.self) {
                value = bool
            } else if let string = try? container.decode(String.self) {
                value = string
            } else if let array = try? container.decode([AnyCodable].self) {
                value = array
            } else if let dict = try? container.decode([String: AnyCodable].self) {
                value = dict
            } else {
                value = NSNull()
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            if let int = value as? Int {
                try container.encode(int)
            } else if let double = value as? Double {
                try container.encode(double)
            } else if let bool = value as? Bool {
                try container.encode(bool)
            } else if let string = value as? String {
                try container.encode(string)
            } else if let array = value as? [AnyCodable] {
                try container.encode(array)
            } else if let dict = value as? [String: AnyCodable] {
                try container.encode(dict)
            } else {
                try container.encodeNil()
            }
        }
    }
    """#

    // MARK: Go

    private static func goType(_ type: QuickTypeInferredType, registry: QuickTypeRegistry) -> String {
        switch type {
        case .null, .any, .union:
            return "interface{}"
        case .bool:
            return "bool"
        case .int:
            return "int64"
        case .double:
            return "float64"
        case .string:
            return "string"
        case .array(let element):
            return "[]" + goType(element, registry: registry)
        case .object(let shape):
            return registry.name(forShape: shape)
        }
    }

    /// encoding/json 只接受由字母、数字和部分标点组成的键名，其余键名（含空键）写进标签也不生效。
    private static func isValidGoTagName(_ key: String) -> Bool {
        !key.isEmpty && key.unicodeScalars.allSatisfy { scalar in
            "!#$%&()*+-./:;<=>?@[]^_{|}~ ".unicodeScalars.contains(scalar) || QuickTypeModel.isGoNameScalar(scalar)
        }
    }

    private static func goTag(_ key: String, optional: Bool) -> String {
        guard isValidGoTagName(key) else {
            return "// encoding/json cannot match key \(tsQuotedKey(key))"
        }
        // 单独的 "-" 表示忽略该字段，加逗号才表示键名就是 "-"。
        let options = optional ? ",omitempty" : (key == "-" ? "," : "")
        return "`json:\"\(key)\(options)\"`"
    }

    private static func renderGo(root: QuickTypeInferredType, registry: QuickTypeRegistry, rootName: String) -> String {
        var blocks: [String] = []
        for declaration in registry.declarations {
            var lines: [String] = ["type \(declaration.name) struct {"]
            var used = QuickTypeNamePool()
            var rows: [(name: String, type: String, tag: String)] = []
            for field in declaration.fields {
                let name = QuickTypeModel.goFieldName(field.name, used: &used)
                let (base, nullable) = QuickTypeModel.stripNull(field.type)
                var typeText = goType(base, registry: registry)
                let optional = field.optional || nullable
                if optional && !typeText.hasPrefix("[]") && typeText != "interface{}" {
                    typeText = "*" + typeText
                }
                rows.append((name: name, type: typeText, tag: goTag(field.name, optional: optional)))
            }
            let nameWidth = rows.map { $0.name.count }.max() ?? 0
            let typeWidth = rows.map { $0.type.count }.max() ?? 0
            for row in rows {
                let namePadding = String(repeating: " ", count: nameWidth - row.name.count)
                let typePadding = String(repeating: " ", count: typeWidth - row.type.count)
                lines.append("\t\(row.name)\(namePadding) \(row.type)\(typePadding) \(row.tag)")
            }
            lines.append("}")
            blocks.append(lines.joined(separator: "\n"))
        }
        if !QuickTypeModel.isObjectType(root) {
            blocks.append("type \(rootName) \(goType(root, registry: registry))")
        }
        return "package main\n\n" + blocks.joined(separator: "\n\n")
    }

    // MARK: Python

    private static func pythonType(_ type: QuickTypeInferredType, registry: QuickTypeRegistry, forceOptional: Bool = false) -> String {
        let core = pythonCoreType(type, registry: registry)
        if forceOptional && !core.hasPrefix("Optional[") {
            return "Optional[\(core)]"
        }
        return core
    }

    private static func pythonCoreType(_ type: QuickTypeInferredType, registry: QuickTypeRegistry) -> String {
        switch type {
        case .null:
            return "Any"
        case .bool:
            return "bool"
        case .int:
            return "int"
        case .double:
            return "float"
        case .string:
            return "str"
        case .any:
            return "Any"
        case .array(let element):
            return "List[\(pythonType(element, registry: registry))]"
        case .object(let shape):
            return registry.name(forShape: shape)
        case .union(let members):
            let nonNull = members.filter { $0 != .null }
            let nullable = nonNull.count != members.count
            let inner: String
            if nonNull.isEmpty {
                inner = "Any"
            } else if nonNull.count == 1 {
                inner = pythonCoreType(nonNull[0], registry: registry)
            } else {
                inner = "Union[\(nonNull.map { pythonCoreType($0, registry: registry) }.joined(separator: ", "))]"
            }
            return nullable ? "Optional[\(inner)]" : inner
        }
    }

    private static func containsWord(_ word: String, in text: String) -> Bool {
        text.range(of: "\\b\(word)\\b", options: .regularExpression) != nil
    }

    private static func renderPython(root: QuickTypeInferredType, registry: QuickTypeRegistry, rootName: String) -> String {
        var blocks: [String] = []
        for declaration in registry.declarations {
            var lines: [String] = ["@dataclass", "class \(declaration.name):"]
            if declaration.fields.isEmpty {
                lines.append("    pass")
            } else {
                var used = QuickTypeNamePool()
                for field in declaration.fields {
                    let name = QuickTypeModel.pythonFieldName(field.name, used: &used)
                    let type = pythonType(field.type, registry: registry, forceOptional: field.optional)
                    lines.append("    \(name): \(type)")
                }
            }
            blocks.append(lines.joined(separator: "\n"))
        }
        if !QuickTypeModel.isObjectType(root) {
            blocks.append("\(rootName) = \(pythonType(root, registry: registry))")
        }
        let body = blocks.joined(separator: "\n\n\n")
        let hasClasses = !registry.declarations.isEmpty
        var typingNames: [String] = []
        for candidate in ["Any", "List", "Optional", "Union"] where containsWord(candidate, in: body) {
            typingNames.append(candidate)
        }
        var headerParts: [String] = []
        if hasClasses {
            headerParts.append("from __future__ import annotations")
        }
        var importLines: [String] = []
        if hasClasses {
            importLines.append("from dataclasses import dataclass")
        }
        if !typingNames.isEmpty {
            importLines.append("from typing import " + typingNames.joined(separator: ", "))
        }
        if !importLines.isEmpty {
            headerParts.append(importLines.joined(separator: "\n"))
        }
        if headerParts.isEmpty {
            return body
        }
        return headerParts.joined(separator: "\n\n") + "\n\n\n" + body
    }
}
