import Foundation

/// 生成的目标语言。
enum QuickTypeLanguage: String, CaseIterable, Identifiable {
    case typescript
    case swift
    case go
    case python

    var id: String { rawValue }

    var title: String {
        switch self {
        case .typescript: return "TypeScript"
        case .swift: return "Swift"
        case .go: return "Go"
        case .python: return "Python"
        }
    }
}

struct QuickTypeOptions: Equatable {
    var rootName: String
    var language: QuickTypeLanguage

    init(rootName: String = "Root", language: QuickTypeLanguage = .typescript) {
        self.rootName = rootName
        self.language = language
    }
}

enum QuickTypeError: LocalizedError, Equatable {
    case emptyInput
    case invalidJSON(String)
    case invalidRootName(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "输入为空，请提供 JSON 内容。"
        case .invalidJSON(let detail):
            return "JSON 解析失败：\(detail)"
        case .invalidRootName(let reason):
            return "根类型名无效：\(reason)"
        }
    }
}

enum QuickTypeLogic {

    static func convert(_ json: String, options: QuickTypeOptions = QuickTypeOptions()) throws -> String {
        let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw QuickTypeError.emptyInput }
        let rootName = try validatedRootName(options.rootName)
        var parser = QuickTypeJSONParser(trimmed)
        let value = try parser.parse()
        let rootType = QuickTypeModel.infer(value)
        let registry = QuickTypeRegistry(rootName: rootName, language: options.language)
        registry.build(root: rootType)
        return QuickTypeRenderer.render(root: rootType, registry: registry, rootName: rootName, language: options.language)
    }

    static func convert(_ json: String, language: QuickTypeLanguage, rootName: String = "Root") throws -> String {
        try convert(json, options: QuickTypeOptions(rootName: rootName, language: language))
    }

    private static func validatedRootName(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw QuickTypeError.invalidRootName("不能为空") }
        guard let first = name.unicodeScalars.first,
              CharacterSet.letters.contains(first) || first == "_" else {
            throw QuickTypeError.invalidRootName("需以字母或下划线开头：\(name)")
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        guard name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw QuickTypeError.invalidRootName("只能包含字母、数字和下划线：\(name)")
        }
        return name
    }
}
