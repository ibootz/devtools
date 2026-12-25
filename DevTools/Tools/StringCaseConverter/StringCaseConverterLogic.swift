import Foundation

/// 支持的命名风格。
enum StringCaseStyle: String, CaseIterable, Identifiable {
    case camelCase
    case pascalCase
    case snakeCase
    case constantCase
    case kebabCase
    case trainCase
    case dotCase
    case pathCase
    case titleCase
    case sentenceCase
    case lowercase
    case uppercase
    case flatcase
    case cobolCase

    var id: String { rawValue }

    /// 界面显示名。
    var title: String {
        switch self {
        case .camelCase: return "camelCase"
        case .pascalCase: return "PascalCase"
        case .snakeCase: return "snake_case"
        case .constantCase: return "CONSTANT_CASE"
        case .kebabCase: return "kebab-case"
        case .trainCase: return "Train-Case"
        case .dotCase: return "dot.case"
        case .pathCase: return "path/case"
        case .titleCase: return "Title Case"
        case .sentenceCase: return "Sentence case"
        case .lowercase: return "lowercase"
        case .uppercase: return "UPPERCASE"
        case .flatcase: return "flatcase"
        case .cobolCase: return "COBOL-CASE"
        }
    }
}

/// 某个命名风格下的转换结果。
struct CaseConversion: Equatable, Identifiable {
    let style: StringCaseStyle
    let value: String

    var id: String { style.rawValue }
    var title: String { style.title }
}

/// 字符串命名风格转换的纯逻辑实现。
enum StringCaseConverterLogic {

    /// 把任意输入拆分为单词：
    /// - 非字母数字字符（空格、下划线、连字符、点、斜杠、标点等）一律作为分隔符；
    /// - 小写/数字后跟大写处切分（`camelCase` → `camel` `Case`）；
    /// - 连续大写缩写后跟“大写+小写”处切分（`HTTPServer` → `HTTP` `Server`）；
    /// - 数字保留在前一个词内（`userID2Name` → `user` `ID2` `Name`）。
    static func words(in input: String) -> [String] {
        let characters = Array(input)
        var tokens: [String] = []
        var current = ""

        func flush() {
            if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }

        for (index, character) in characters.enumerated() {
            guard character.isLetter || character.isNumber else {
                flush()
                continue
            }
            if !current.isEmpty {
                let previous = characters[index - 1]
                let previousIsAlphanumeric = previous.isLetter || previous.isNumber
                if previousIsAlphanumeric && character.isUppercase {
                    if !previous.isUppercase {
                        flush()
                    } else {
                        let nextIsLowercase: Bool = {
                            guard index + 1 < characters.count else { return false }
                            let next = characters[index + 1]
                            return next.isLetter && next.isLowercase
                        }()
                        if nextIsLowercase {
                            flush()
                        }
                    }
                }
            }
            current.append(character)
        }
        flush()
        return tokens
    }

    /// 把输入转换为指定命名风格；空输入或纯分隔符输入返回空字符串。
    static func convert(_ input: String, to style: StringCaseStyle) -> String {
        join(words(in: input), as: style)
    }

    private static func join(_ tokens: [String], as style: StringCaseStyle) -> String {
        guard !tokens.isEmpty else { return "" }

        switch style {
        case .camelCase:
            let first = tokens[0].lowercased()
            return first + tokens.dropFirst().map(capitalized).joined()
        case .pascalCase:
            return tokens.map(capitalized).joined()
        case .snakeCase:
            return tokens.map { $0.lowercased() }.joined(separator: "_")
        case .constantCase:
            return tokens.map { $0.uppercased() }.joined(separator: "_")
        case .kebabCase:
            return tokens.map { $0.lowercased() }.joined(separator: "-")
        case .trainCase:
            return tokens.map(capitalized).joined(separator: "-")
        case .dotCase:
            return tokens.map { $0.lowercased() }.joined(separator: ".")
        case .pathCase:
            return tokens.map { $0.lowercased() }.joined(separator: "/")
        case .titleCase:
            return tokens.map(capitalized).joined(separator: " ")
        case .sentenceCase:
            let rest = tokens.dropFirst().map { $0.lowercased() }
            return ([capitalized(tokens[0])] + rest).joined(separator: " ")
        case .lowercase:
            return tokens.map { $0.lowercased() }.joined(separator: " ")
        case .uppercase:
            return tokens.map { $0.uppercased() }.joined(separator: " ")
        case .flatcase:
            return tokens.map { $0.lowercased() }.joined()
        case .cobolCase:
            return tokens.map { $0.uppercased() }.joined(separator: "-")
        }
    }

    /// 一次输出全部命名风格的结果（保持 `StringCaseStyle.allCases` 顺序）。
    static func convertAll(_ input: String) -> [CaseConversion] {
        let tokens = words(in: input)
        return StringCaseStyle.allCases.map { style in
            CaseConversion(style: style, value: join(tokens, as: style))
        }
    }

    /// 首字母用 Unicode 标题大小写映射：`ß` → `Ss`、`ǆ` → `ǅ`，与全大写映射（`SS`、`Ǆ`）不同。
    private static func capitalized(_ word: String) -> String {
        guard let first = word.unicodeScalars.first else { return "" }
        return first.properties.titlecaseMapping + String(word.unicodeScalars.dropFirst()).lowercased()
    }
}
