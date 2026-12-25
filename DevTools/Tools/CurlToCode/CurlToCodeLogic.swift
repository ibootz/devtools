import Foundation

/// 代码生成的目标语言。
enum CurlTargetLanguage: String, CaseIterable, Identifiable {
    case swift
    case python
    case javascript
    case go

    var id: String { rawValue }

    var title: String {
        switch self {
        case .swift: return "Swift"
        case .python: return "Python"
        case .javascript: return "JavaScript"
        case .go: return "Go"
        }
    }
}

struct CurlHeader: Equatable {
    var name: String
    var value: String
}

struct CurlFormField: Equatable {
    var name: String
    /// 文本字段为字面值；文件字段（`@path` / `<path`）为文件路径。
    var value: String
    var isFile: Bool
    /// `;filename=` 与 `;type=` 指定的文件名和内容类型。
    var filename: String? = nil
    var contentType: String? = nil
}

/// 请求体的一段：字面文本，或要在运行时读取的文件。
struct CurlBodyPart: Equatable {
    enum Encoding {
        case raw
        /// `-d @file` 会去掉文件里的换行。
        case strippingNewlines
        /// `--data-urlencode @file` 对文件内容做百分号编码。
        case urlEncoded
    }

    /// 字面文本，或文件路径。
    var text: String
    var isFile: Bool
    var encoding: Encoding = .raw
}

/// 从 cURL 命令解析出的 HTTP 请求模型。
struct CurlRequest: Equatable {
    var method: String
    var url: String
    var headers: [CurlHeader]
    /// 请求体全文；含有文件内容时为 nil，改由 `bodyParts` 给出。
    var body: String?
    var formFields: [CurlFormField]
    var username: String?
    var password: String?
    var followRedirects: Bool
    var compressed: Bool
    var insecure: Bool
    /// 请求体里有文件内容时，按顺序列出各段。
    var bodyParts: [CurlBodyPart] = []
}

/// 解析 cURL 命令时可能抛出的错误。
enum CurlParseError: LocalizedError, Equatable {
    case emptyInput
    case invalidCommand(String)
    case unterminatedQuote
    case missingOptionValue(String)
    case missingURL
    case invalidURL(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "输入为空，请提供 cURL 命令。"
        case .invalidCommand(let name):
            return "无法识别的命令 \"\(name)\"：命令需以 curl 开头。"
        case .unterminatedQuote:
            return "命令中存在未闭合的引号。"
        case .missingOptionValue(let option):
            return "选项 \(option) 缺少参数值。"
        case .missingURL:
            return "命令中缺少 URL。"
        case .invalidURL(let url):
            return "无效的 URL \"\(url)\"：仅支持 http/https 地址。"
        }
    }
}

enum CurlToCodeLogic {

    // MARK: - 公开 API

    /// 解析 cURL 命令为结构化请求。
    static func parse(_ command: String) throws -> CurlRequest {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CurlParseError.emptyInput }
        let tokens = try tokenize(trimmed)
        guard let first = tokens.first else { throw CurlParseError.emptyInput }
        let commandName = (first as NSString).lastPathComponent.lowercased()
        guard commandName == "curl" else {
            throw CurlParseError.invalidCommand(first)
        }
        var arguments = CurlArguments()
        try arguments.read(tokens.dropFirst())
        return try arguments.request()
    }

    /// 把 cURL 命令转换为目标语言代码。
    static func convert(_ command: String, to language: CurlTargetLanguage) throws -> String {
        let request = try parse(command)
        return generate(request, language: language)
    }

    // MARK: - 分词

    /// 按 POSIX shell（加上 bash 的 `$'…'`）拆分参数，遇到未加引号的 `|`、`;`、`&` 即命令结束。
    /// 按字节处理：语法字符都是 ASCII，而 `$'\xE4\xB8\xAD'` 这类转义给出的本来就是字节。
    static func tokenize(_ input: String) throws -> [String] {
        var tokenizer = CurlTokenizer(input)
        return try tokenizer.tokens()
    }

    // MARK: - 辅助解析

    static func parseHeader(_ raw: String) -> CurlHeader? {
        let scalars = raw.unicodeScalars
        guard let colon = scalars.firstIndex(of: ":") else {
            // `-H 'Name;'` 表示发送一个值为空的请求头。
            let text = raw.trimmingCharacters(in: .whitespaces)
            guard text.unicodeScalars.last == ";" else { return nil }
            let name = text.dropLast().trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : CurlHeader(name: name, value: "")
        }
        let name = String(scalars[..<colon]).trimmingCharacters(in: .whitespaces)
        let value = String(scalars[scalars.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        return CurlHeader(name: name, value: value)
    }

    static func parseFormField(_ raw: String) -> CurlFormField? {
        guard var field = parseFormString(raw) else { return nil }
        var rest = field.value.unicodeScalars[...]
        if let marker = rest.first, marker == "@" || marker == "<" {
            field.isFile = true
            rest.removeFirst()
        }
        field.value = formWord(&rest)
        while !rest.isEmpty {
            rest.removeFirst() // 分号
            rest = rest.drop(while: { $0 == " " })
            let parameter = String(rest.prefix(while: { $0 != "=" && $0 != ";" })).lowercased()
            if parameter == "type" || parameter == "filename" {
                rest = rest.dropFirst(parameter.unicodeScalars.count + 1)
                let value = formWord(&rest)
                if parameter == "type" { field.contentType = value } else { field.filename = value }
            } else {
                _ = formWord(&rest)
            }
        }
        return field
    }

    /// 读到分号或结尾为止；用双引号整个包住的词里可以有分号。
    private static func formWord(_ rest: inout Substring.UnicodeScalarView) -> String {
        if rest.first == "\"" {
            var word = String.UnicodeScalarView()
            var tail = rest.dropFirst()
            while let scalar = tail.popFirst() {
                if scalar == "\"" {
                    guard tail.isEmpty || tail.first == ";" else { break }
                    rest = tail
                    return String(word)
                }
                if scalar == "\\", let next = tail.first, next == "\\" || next == "\"" {
                    word.append(next)
                    tail.removeFirst()
                } else {
                    word.append(scalar)
                }
            }
        }
        let word = rest.prefix(while: { $0 != ";" })
        rest = rest[word.endIndex...]
        return String(word)
    }

    static func parseFormString(_ raw: String) -> CurlFormField? {
        let scalars = raw.unicodeScalars
        guard let eq = scalars.firstIndex(of: "=") else { return nil }
        return CurlFormField(
            name: String(scalars[..<eq]),
            value: String(scalars[scalars.index(after: eq)...]),
            isFile: false
        )
    }

    /// 处理 `--data-urlencode`：`name=value` → `name=<percent-encoded value>`，`=value` 只编码值、不带等号。
    static func encodeDataURLEncode(_ raw: String) -> String {
        if raw.hasPrefix("@") { return raw }
        guard let field = parseFormString(raw) else { return percentEncode(raw) }
        return (field.name.isEmpty ? "" : field.name + "=") + percentEncode(field.value)
    }

    static func percentEncode(_ text: String) -> String {
        let hexDigits = Array("0123456789ABCDEF".utf8)
        var out: [UInt8] = []
        out.reserveCapacity(text.utf8.count)
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                 UInt8(ascii: "0")...UInt8(ascii: "9"),
                 UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
                out.append(byte)
            default:
                out.append(UInt8(ascii: "%"))
                out.append(hexDigits[Int(byte >> 4)])
                out.append(hexDigits[Int(byte & 0xF)])
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// 查询串加在片段（`#…`）之前。
    static func appendQuery(_ query: String, to url: String) -> String {
        guard !query.isEmpty else { return url }
        let scalars = url.unicodeScalars
        let end = scalars.firstIndex(of: "#") ?? scalars.endIndex
        let base = String(scalars[..<end])
        let separator: String
        if !base.unicodeScalars.contains("?") {
            separator = "?"
        } else {
            separator = base.hasSuffix("?") || base.hasSuffix("&") ? "" : "&"
        }
        return base + separator + query + String(scalars[end...])
    }
}
