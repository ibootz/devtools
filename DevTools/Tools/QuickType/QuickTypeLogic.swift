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
    case invalidRootName(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "输入为空，请提供 JSON 内容。"
        case .invalidRootName(let reason):
            return "根类型名无效：\(reason)"
        }
    }
}

enum QuickTypeLogic {

    static func convert(_ json: String, options: QuickTypeOptions = QuickTypeOptions()) throws -> String {
        guard !json.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw QuickTypeError.emptyInput }
        let rootName = try validatedRootName(options.rootName, language: options.language)
        return try DeepStack.run {
            // 重复键要全部保留，推断时才能合并它们的类型。
            let schema = QuickTypeModel.infer(try JSONDocument.parse(json, duplicateKeys: .keepAll))
            let registry = QuickTypeRegistry(schema: schema, rootName: rootName, language: options.language)
            return QuickTypeRenderer.render(root: schema.root, registry: registry, rootName: rootName, language: options.language)
        }
    }

    static func convert(_ json: String, language: QuickTypeLanguage, rootName: String = "Root") throws -> String {
        try convert(json, options: QuickTypeOptions(rootName: rootName, language: language))
    }

    private static func validatedRootName(_ raw: String, language: QuickTypeLanguage) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw QuickTypeError.invalidRootName("不能为空") }
        guard let first = name.unicodeScalars.first,
              first.properties.isIDStart || first == "_" else {
            throw QuickTypeError.invalidRootName("需以字母或下划线开头：\(name)")
        }
        let isAllowed = language == .go ? QuickTypeModel.isGoNameScalar : QuickTypeModel.isNameScalar
        guard name.unicodeScalars.allSatisfy({ $0 == "_" || isAllowed($0) }) else {
            throw QuickTypeError.invalidRootName("只能包含字母、数字和下划线：\(name)")
        }
        guard !QuickTypeRegistry.reservedNames(for: language).contains(name) else {
            throw QuickTypeError.invalidRootName("\(name) 是 \(language.title) 的关键字或内置名称")
        }
        return name
    }
}
