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
}

/// 从 cURL 命令解析出的 HTTP 请求模型。
struct CurlRequest: Equatable {
    var method: String
    var url: String
    var headers: [CurlHeader]
    var body: String?
    var formFields: [CurlFormField]
    var username: String?
    var password: String?
    var followRedirects: Bool
    var compressed: Bool
    var insecure: Bool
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
        let rawTokens = try tokenize(trimmed)
        guard let first = rawTokens.first else { throw CurlParseError.emptyInput }
        let commandName = (first as NSString).lastPathComponent.lowercased()
        guard commandName == "curl" else {
            throw CurlParseError.invalidCommand(first)
        }
        let tokens = expandShortOptions(rawTokens)

        var method: String?
        var url: String?
        var headers: [CurlHeader] = []
        var dataParts: [String] = []
        var formFields: [CurlFormField] = []
        var username: String?
        var password: String?
        var isHead = false
        var isGet = false
        var compressed = false
        var insecure = false
        var followRedirects = false
        var isJSON = false

        var i = 1
        while i < tokens.count {
            var arg = tokens[i]
            var inlineValue: String?
            if arg.hasPrefix("--"), let eq = arg.range(of: "=") {
                let name = String(arg[..<eq.lowerBound])
                if Self.longOptionsWithValue.contains(name) {
                    inlineValue = String(arg[eq.upperBound...])
                    arg = name
                }
            }

            func takeValue(_ option: String) throws -> String {
                if let inlineValue { return inlineValue }
                i += 1
                guard i < tokens.count else {
                    throw CurlParseError.missingOptionValue(option)
                }
                return tokens[i]
            }

            switch arg {
            case "--":
                i += 1
                if i < tokens.count, url == nil {
                    url = tokens[i]
                }
                i = tokens.count
            case "-X", "--request":
                method = try takeValue(arg).uppercased()
            case "-H", "--header":
                let raw = try takeValue(arg)
                if let header = parseHeader(raw) {
                    headers.append(header)
                }
            case "-d", "--data", "--data-ascii", "--data-raw", "--data-binary":
                dataParts.append(try takeValue(arg))
            case "--data-urlencode":
                let raw = try takeValue(arg)
                dataParts.append(encodeDataURLEncode(raw))
            case "-F", "--form":
                let raw = try takeValue(arg)
                if let field = parseFormField(raw) {
                    formFields.append(field)
                }
            case "--form-string":
                let raw = try takeValue(arg)
                if let field = parseFormString(raw) {
                    formFields.append(field)
                }
            case "--json":
                isJSON = true
                dataParts.append(try takeValue(arg))
            case "-u", "--user":
                let raw = try takeValue(arg)
                if let colon = raw.firstIndex(of: ":") {
                    username = String(raw[..<colon])
                    password = String(raw[raw.index(after: colon)...])
                } else {
                    username = raw
                    password = ""
                }
            case "-I", "--head":
                isHead = true
            case "-G", "--get":
                isGet = true
            case "--compressed":
                compressed = true
            case "-k", "--insecure":
                insecure = true
            case "-L", "--location":
                followRedirects = true
            case "-A", "--user-agent":
                let value = try takeValue(arg)
                setHeaderIfAbsent(CurlHeader(name: "User-Agent", value: value), in: &headers)
            case "-b", "--cookie":
                let value = try takeValue(arg)
                setHeaderIfAbsent(CurlHeader(name: "Cookie", value: value), in: &headers)
            case "-e", "--referer":
                let value = try takeValue(arg)
                setHeaderIfAbsent(CurlHeader(name: "Referer", value: value), in: &headers)
            case "--url":
                url = try takeValue(arg)
            case "-o", "--output", "-c", "--cookie-jar", "-m", "--max-time", "--connect-timeout",
                 "-x", "--proxy", "-w", "--write-out", "-T", "--upload-file", "--cacert",
                 "--cert", "--key", "-r", "--range", "--retry", "--retry-delay", "--retry-max-time",
                 "--limit-rate", "--interface", "--dns-servers", "--resolve", "--connect-to",
                 "-E", "--cert-type", "--key-type", "--pass", "--proxy-user", "-U",
                 "-D", "--dump-header", "--oauth2-bearer", "--aws-sigv4":
                _ = try takeValue(arg)
            case "-s", "--silent", "-S", "--show-error", "-v", "--verbose", "-f", "--fail",
                 "-i", "--include", "--http1.1", "--http2", "--http2-prior-knowledge",
                 "--tlsv1.2", "--tlsv1.3", "-N", "--no-buffer", "-4", "-6", "--fail-with-body",
                 "--no-keepalive", "-q", "--disable", "--raw", "--tr-encoding":
                break
            default:
                if arg.hasPrefix("-") {
                    // 未知选项：忽略
                } else if url == nil {
                    url = arg
                }
            }
            i += 1
        }

        guard let rawURL = url, !rawURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CurlParseError.missingURL
        }
        var finalURL = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: finalURL),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else {
            throw CurlParseError.invalidURL(finalURL)
        }

        var body: String?
        if formFields.isEmpty, !dataParts.isEmpty {
            let joined = dataParts.joined(separator: "&")
            if isGet {
                finalURL = appendQuery(joined, to: finalURL)
            } else {
                body = joined
            }
        }

        let finalMethod: String
        if let explicit = method {
            finalMethod = explicit
        } else if isHead {
            finalMethod = "HEAD"
        } else if !formFields.isEmpty || body != nil {
            finalMethod = "POST"
        } else {
            finalMethod = "GET"
        }

        let existingNames = Set(headers.map { $0.name.lowercased() })
        if isJSON {
            if !existingNames.contains("content-type") {
                headers.append(CurlHeader(name: "Content-Type", value: "application/json"))
            }
            if !existingNames.contains("accept") {
                headers.append(CurlHeader(name: "Accept", value: "application/json"))
            }
        } else if body != nil, !existingNames.contains("content-type") {
            headers.append(CurlHeader(name: "Content-Type", value: "application/x-www-form-urlencoded"))
        }
        if compressed, !existingNames.contains("accept-encoding") {
            headers.append(CurlHeader(name: "Accept-Encoding", value: "gzip, deflate"))
        }

        return CurlRequest(
            method: finalMethod,
            url: finalURL,
            headers: headers,
            body: body,
            formFields: formFields,
            username: username,
            password: password,
            followRedirects: followRedirects,
            compressed: compressed,
            insecure: insecure
        )
    }

    /// 把 cURL 命令转换为目标语言代码。
    static func convert(_ command: String, to language: CurlTargetLanguage) throws -> String {
        let request = try parse(command)
        return generate(request, language: language)
    }

    // MARK: - 分词

    static func tokenize(_ input: String) throws -> [String] {
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let chars = Array(normalized)
        var tokens: [String] = []
        var current = ""
        var hasToken = false
        var i = 0

        func isSeparator(_ c: Character) -> Bool {
            c == " " || c == "\t" || c == "\n" || c == "\r"
        }

        while i < chars.count {
            let c = chars[i]
            if isSeparator(c) {
                if hasToken {
                    tokens.append(current)
                    current = ""
                    hasToken = false
                }
                i += 1
                continue
            }
            if c == "\\" {
                if i + 1 < chars.count, chars[i + 1] == "\n" {
                    i += 2
                    continue
                }
                if i + 2 < chars.count, chars[i + 1] == "\r", chars[i + 2] == "\n" {
                    i += 3
                    continue
                }
                if i + 1 < chars.count {
                    hasToken = true
                    current.append(chars[i + 1])
                    i += 2
                } else {
                    i += 1
                }
                continue
            }
            if c == "'" {
                hasToken = true
                i += 1
                var closed = false
                while i < chars.count {
                    if chars[i] == "'" {
                        closed = true
                        i += 1
                        break
                    }
                    current.append(chars[i])
                    i += 1
                }
                if !closed { throw CurlParseError.unterminatedQuote }
                continue
            }
            if c == "\"" {
                hasToken = true
                i += 1
                var closed = false
                while i < chars.count {
                    let ch = chars[i]
                    if ch == "\"" {
                        closed = true
                        i += 1
                        break
                    }
                    if ch == "\\", i + 1 < chars.count {
                        let next = chars[i + 1]
                        switch next {
                        case "\"", "\\", "$", "`":
                            current.append(next)
                            i += 2
                        case "\n":
                            i += 2
                        case "\r":
                            if i + 2 < chars.count, chars[i + 2] == "\n" {
                                i += 3
                            } else {
                                current.append(next)
                                i += 2
                            }
                        default:
                            current.append("\\")
                            current.append(next)
                            i += 2
                        }
                        continue
                    }
                    current.append(ch)
                    i += 1
                }
                if !closed { throw CurlParseError.unterminatedQuote }
                continue
            }
            if c == "$", i + 1 < chars.count, chars[i + 1] == "'" {
                hasToken = true
                i += 2
                var closed = false
                while i < chars.count {
                    let ch = chars[i]
                    if ch == "'" {
                        closed = true
                        i += 1
                        break
                    }
                    if ch == "\\", i + 1 < chars.count {
                        let next = chars[i + 1]
                        switch next {
                        case "n": current.append("\n"); i += 2
                        case "r": current.append("\r"); i += 2
                        case "t": current.append("\t"); i += 2
                        case "\\": current.append("\\"); i += 2
                        case "'": current.append("'"); i += 2
                        case "\"": current.append("\""); i += 2
                        case "x":
                            if i + 3 < chars.count,
                               let value = UInt8(String(chars[(i + 2)...(i + 3)]), radix: 16) {
                                current.append(Character(UnicodeScalar(value)))
                                i += 4
                            } else {
                                current.append(next)
                                i += 2
                            }
                        case "u":
                            if i + 5 < chars.count,
                               let value = UInt32(String(chars[(i + 2)...(i + 5)]), radix: 16),
                               let scalar = UnicodeScalar(value) {
                                current.append(Character(scalar))
                                i += 6
                            } else {
                                current.append(next)
                                i += 2
                            }
                        default:
                            current.append("\\")
                            current.append(next)
                            i += 2
                        }
                        continue
                    }
                    current.append(ch)
                    i += 1
                }
                if !closed { throw CurlParseError.unterminatedQuote }
                continue
            }
            hasToken = true
            current.append(c)
            i += 1
        }
        if hasToken {
            tokens.append(current)
        }
        return tokens
    }

    /// 展开组合短选项：`-XPOST` → `-X POST`，`-sSL` → `-s -S -L`。
    private static func expandShortOptions(_ tokens: [String]) -> [String] {
        let valueShort: Set<Character> = ["X", "H", "d", "F", "u", "A", "b", "e", "o", "m", "x", "c", "w", "T", "r", "K", "U", "E", "D"]
        var out: [String] = []
        for (idx, token) in tokens.enumerated() {
            if idx == 0 || token.hasPrefix("--") || token.count <= 2 || !token.hasPrefix("-") {
                out.append(token)
                continue
            }
            let chars = Array(token.dropFirst())
            if let first = chars.first, valueShort.contains(first) {
                out.append("-\(first)")
                let rest = String(chars.dropFirst())
                if !rest.isEmpty { out.append(rest) }
                continue
            }
            if chars.allSatisfy({ !valueShort.contains($0) }) {
                for c in chars { out.append("-\(c)") }
            } else {
                out.append(token)
            }
        }
        return out
    }

    private static let longOptionsWithValue: Set<String> = [
        "--request", "--header", "--data", "--data-ascii", "--data-raw", "--data-binary",
        "--data-urlencode", "--form", "--form-string", "--json", "--user", "--user-agent",
        "--cookie", "--referer", "--url", "--output", "--cookie-jar", "--max-time",
        "--connect-timeout", "--proxy", "--write-out", "--upload-file", "--cacert", "--cert",
        "--key", "--range", "--retry", "--retry-delay", "--retry-max-time", "--limit-rate",
        "--interface", "--dns-servers", "--resolve", "--connect-to", "--cert-type",
        "--key-type", "--pass", "--proxy-user", "--dump-header", "--oauth2-bearer", "--aws-sigv4",
    ]

    // MARK: - 辅助解析

    static func parseHeader(_ raw: String) -> CurlHeader? {
        guard let colon = raw.firstIndex(of: ":") else { return nil }
        let name = raw[..<colon].trimmingCharacters(in: .whitespaces)
        let value = raw[raw.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        return CurlHeader(name: name, value: value)
    }

    private static func setHeaderIfAbsent(_ header: CurlHeader, in headers: inout [CurlHeader]) {
        if !headers.contains(where: { $0.name.lowercased() == header.name.lowercased() }) {
            headers.append(header)
        }
    }

    static func parseFormField(_ raw: String) -> CurlFormField? {
        guard let eq = raw.firstIndex(of: "=") else { return nil }
        let name = String(raw[..<eq])
        let rest = String(raw[raw.index(after: eq)...])
        if rest.hasPrefix("@") || rest.hasPrefix("<") {
            var path = String(rest.dropFirst())
            if let semi = path.firstIndex(of: ";") {
                path = String(path[..<semi])
            }
            return CurlFormField(name: name, value: path, isFile: true)
        }
        return CurlFormField(name: name, value: rest, isFile: false)
    }

    static func parseFormString(_ raw: String) -> CurlFormField? {
        guard let eq = raw.firstIndex(of: "=") else { return nil }
        let name = String(raw[..<eq])
        let value = String(raw[raw.index(after: eq)...])
        return CurlFormField(name: name, value: value, isFile: false)
    }

    /// 处理 `--data-urlencode`：`name=value` → `name=<percent-encoded value>`。
    static func encodeDataURLEncode(_ raw: String) -> String {
        if raw.hasPrefix("@") { return raw }
        if let eq = raw.firstIndex(of: "=") {
            let name = String(raw[..<eq])
            let value = String(raw[raw.index(after: eq)...])
            return name + "=" + percentEncode(value)
        }
        return percentEncode(raw)
    }

    static func percentEncode(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var out = ""
        for scalar in text.unicodeScalars {
            if allowed.contains(scalar) {
                out.unicodeScalars.append(scalar)
            } else {
                for byte in String(scalar).utf8 {
                    out += String(format: "%%%02X", byte)
                }
            }
        }
        return out
    }

    static func appendQuery(_ query: String, to url: String) -> String {
        guard !query.isEmpty else { return url }
        let separator = url.contains("?") ? "&" : "?"
        return url + separator + query
    }

    // MARK: - 代码生成

    static func generate(_ request: CurlRequest, language: CurlTargetLanguage) -> String {
        switch language {
        case .swift: return generateSwift(request)
        case .python: return generatePython(request)
        case .javascript: return generateJavaScript(request)
        case .go: return generateGo(request)
        }
    }

    /// Python / JS / Go 通用的双引号字符串字面量。
    static func doubleQuotedLiteral(_ text: String) -> String {
        quoted(text, controlFormat: "\\u%04x")
    }

    /// Swift 只认 `\u{…}` 形式的 Unicode 转义。
    static func swiftLiteral(_ text: String) -> String {
        quoted(text, controlFormat: "\\u{%04x}")
    }

    private static func quoted(_ text: String, controlFormat: String) -> String {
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
                    out += String(format: controlFormat, scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }

    private static func generateSwift(_ request: CurlRequest) -> String {
        var lines: [String] = []
        let hasForms = !request.formFields.isEmpty
        lines.append("import Foundation")
        lines.append("")

        if hasForms {
            lines.append("let boundary = \"Boundary-\\(UUID().uuidString)\"")
            lines.append("var body = Data()")
            lines.append("func appendBody(_ text: String) {")
            lines.append("    body.append(Data(text.utf8))")
            lines.append("}")
            for field in request.formFields {
                if field.isFile {
                    lines.append("let fileURL = URL(fileURLWithPath: \(swiftLiteral(field.value)))")
                    lines.append("let fileData = try Data(contentsOf: fileURL)")
                    lines.append("appendBody(\"--\\(boundary)\\r\\n\")")
                    let disposition = "Content-Disposition: form-data; name=\"\(field.name)\"; filename=\"\(field.value)\"\r\n\r\n"
                    lines.append("appendBody(\(swiftLiteral(disposition)))")
                    lines.append("body.append(fileData)")
                    lines.append("appendBody(\"\\r\\n\")")
                } else {
                    lines.append("appendBody(\"--\\(boundary)\\r\\n\")")
                    let disposition = "Content-Disposition: form-data; name=\"\(field.name)\"\r\n\r\n"
                    lines.append("appendBody(\(swiftLiteral(disposition)))")
                    lines.append("appendBody(\(swiftLiteral(field.value + "\r\n")))")
                }
            }
            lines.append("appendBody(\"--\\(boundary)--\\r\\n\")")
            lines.append("")
        }

        if request.insecure {
            lines.append("// Note: -k/--insecure was used; URLSession rejects self-signed certificates by default.")
            lines.append("// Configure a URLSessionDelegate to accept the server certificate if needed.")
        }
        lines.append("var request = URLRequest(url: URL(string: \(swiftLiteral(request.url)))!)")
        lines.append("request.httpMethod = \(swiftLiteral(request.method))")
        for header in request.headers {
            lines.append("request.setValue(\(swiftLiteral(header.value)), forHTTPHeaderField: \(swiftLiteral(header.name)))")
        }
        if let user = request.username {
            let token = Data("\(user):\(request.password ?? "")".utf8).base64EncodedString()
            lines.append("request.setValue(\(swiftLiteral("Basic \(token)")), forHTTPHeaderField: \"Authorization\")")
        }
        if hasForms {
            lines.append("request.setValue(\"multipart/form-data; boundary=\\(boundary)\", forHTTPHeaderField: \"Content-Type\")")
            lines.append("request.httpBody = body")
        } else if let body = request.body {
            lines.append("request.httpBody = Data(\(swiftLiteral(body)).utf8)")
        }
        lines.append("")
        lines.append("let task = URLSession.shared.dataTask(with: request) { data, response, error in")
        lines.append("    if let error = error {")
        lines.append("        print(\"Error: \\(error)\")")
        lines.append("        return")
        lines.append("    }")
        lines.append("    if let data = data {")
        lines.append("        print(String(data: data, encoding: .utf8) ?? \"\")")
        lines.append("    }")
        lines.append("}")
        lines.append("task.resume()")
        return lines.joined(separator: "\n")
    }

    private static func generatePython(_ request: CurlRequest) -> String {
        var lines: [String] = []
        let hasForms = !request.formFields.isEmpty
        lines.append("import requests")
        lines.append("")
        lines.append("url = \(doubleQuotedLiteral(request.url))")
        if !request.headers.isEmpty {
            lines.append("headers = {")
            for header in request.headers {
                lines.append("    \(doubleQuotedLiteral(header.name)): \(doubleQuotedLiteral(header.value)),")
            }
            lines.append("}")
        }
        if hasForms {
            let textFields = request.formFields.filter { !$0.isFile }
            let fileFields = request.formFields.filter { $0.isFile }
            if !textFields.isEmpty {
                lines.append("data = {")
                for field in textFields {
                    lines.append("    \(doubleQuotedLiteral(field.name)): \(doubleQuotedLiteral(field.value)),")
                }
                lines.append("}")
            }
            if !fileFields.isEmpty {
                lines.append("files = {")
                for field in fileFields {
                    lines.append("    \(doubleQuotedLiteral(field.name)): open(\(doubleQuotedLiteral(field.value)), \"rb\"),")
                }
                lines.append("}")
            }
        } else if let body = request.body {
            lines.append("data = \(doubleQuotedLiteral(body))")
        }
        lines.append("")

        var args: [String] = ["url"]
        if !request.headers.isEmpty { args.append("headers=headers") }
        if hasForms {
            if request.formFields.contains(where: { !$0.isFile }) { args.append("data=data") }
            if request.formFields.contains(where: { $0.isFile }) { args.append("files=files") }
        } else if request.body != nil {
            args.append("data=data")
        }
        if let user = request.username {
            args.append("auth=(\(doubleQuotedLiteral(user)), \(doubleQuotedLiteral(request.password ?? "")))")
        }
        if request.insecure {
            args.append("verify=False")
        }
        let method = request.method.lowercased()
        let supported: Set<String> = ["get", "post", "put", "delete", "patch", "head", "options"]
        let call: String
        if supported.contains(method) {
            call = "requests.\(method)(\(args.joined(separator: ", ")))"
        } else {
            call = "requests.request(\(doubleQuotedLiteral(request.method)), \(args.joined(separator: ", ")))"
        }
        lines.append("response = \(call)")
        lines.append("print(response.text)")
        return lines.joined(separator: "\n")
    }

    private static func generateJavaScript(_ request: CurlRequest) -> String {
        var lines: [String] = []
        let hasForms = !request.formFields.isEmpty
        if hasForms {
            lines.append("const formData = new FormData();")
            for field in request.formFields {
                if field.isFile {
                    lines.append("formData.append(\(doubleQuotedLiteral(field.name)), fileInput.files[0]); // file: \(field.value)")
                } else {
                    lines.append("formData.append(\(doubleQuotedLiteral(field.name)), \(doubleQuotedLiteral(field.value)));")
                }
            }
            lines.append("")
        }
        if request.insecure {
            lines.append("// Note: -k/--insecure is not supported by fetch; TLS verification depends on the runtime.")
        }
        var headerEntries: [String] = []
        for header in request.headers {
            headerEntries.append("    \(doubleQuotedLiteral(header.name)): \(doubleQuotedLiteral(header.value)),")
        }
        if let user = request.username {
            headerEntries.append("    \"Authorization\": \"Basic \" + btoa(\(doubleQuotedLiteral("\(user):\(request.password ?? "")"))),")
        }
        lines.append("const response = await fetch(\(doubleQuotedLiteral(request.url)), {")
        lines.append("  method: \(doubleQuotedLiteral(request.method)),")
        if !headerEntries.isEmpty {
            lines.append("  headers: {")
            lines.append(contentsOf: headerEntries)
            lines.append("  },")
        }
        if hasForms {
            lines.append("  body: formData,")
        } else if let body = request.body {
            lines.append("  body: \(doubleQuotedLiteral(body)),")
        }
        lines.append("});")
        lines.append("const text = await response.text();")
        lines.append("console.log(text);")
        return lines.joined(separator: "\n")
    }

    private static func generateGo(_ request: CurlRequest) -> String {
        let hasForms = !request.formFields.isEmpty
        let hasBody = request.body != nil && !hasForms
        var imports: [String] = ["fmt", "io", "net/http"]
        if hasBody { imports.append("strings") }
        if hasForms {
            imports.append("bytes")
            imports.append("mime/multipart")
        }
        if request.insecure { imports.append("crypto/tls") }
        imports.sort()

        var lines: [String] = []
        lines.append("package main")
        lines.append("")
        lines.append("import (")
        for imp in imports {
            lines.append("\t\"\(imp)\"")
        }
        lines.append(")")
        lines.append("")
        lines.append("func main() {")

        if request.insecure {
            lines.append("\ttransport := &http.Transport{")
            lines.append("\t\tTLSClientConfig: &tls.Config{InsecureSkipVerify: true},")
            lines.append("\t}")
            lines.append("\tclient := &http.Client{Transport: transport}")
            lines.append("")
        }

        if hasForms {
            lines.append("\tvar buf bytes.Buffer")
            lines.append("\twriter := multipart.NewWriter(&buf)")
            for field in request.formFields {
                if field.isFile {
                    lines.append("\t// File field \(doubleQuotedLiteral(field.name)): send contents of \(doubleQuotedLiteral(field.value)).")
                    lines.append("\t// part, err := writer.CreateFormFile(\(doubleQuotedLiteral(field.name)), \(doubleQuotedLiteral(field.value)))")
                } else {
                    lines.append("\t_ = writer.WriteField(\(doubleQuotedLiteral(field.name)), \(doubleQuotedLiteral(field.value)))")
                }
            }
            lines.append("\t_ = writer.Close()")
            lines.append("")
            lines.append("\treq, err := http.NewRequest(\(doubleQuotedLiteral(request.method)), \(doubleQuotedLiteral(request.url)), &buf)")
        } else if let body = request.body {
            lines.append("\tpayload := strings.NewReader(\(doubleQuotedLiteral(body)))")
            lines.append("")
            lines.append("\treq, err := http.NewRequest(\(doubleQuotedLiteral(request.method)), \(doubleQuotedLiteral(request.url)), payload)")
        } else {
            lines.append("\treq, err := http.NewRequest(\(doubleQuotedLiteral(request.method)), \(doubleQuotedLiteral(request.url)), nil)")
        }
        lines.append("\tif err != nil {")
        lines.append("\t\tpanic(err)")
        lines.append("\t}")
        for header in request.headers {
            lines.append("\treq.Header.Add(\(doubleQuotedLiteral(header.name)), \(doubleQuotedLiteral(header.value)))")
        }
        if hasForms {
            lines.append("\treq.Header.Set(\"Content-Type\", writer.FormDataContentType())")
        }
        if let user = request.username {
            lines.append("\treq.SetBasicAuth(\(doubleQuotedLiteral(user)), \(doubleQuotedLiteral(request.password ?? "")))")
        }
        lines.append("")
        let client = request.insecure ? "client" : "http.DefaultClient"
        lines.append("\tres, err := \(client).Do(req)")
        lines.append("\tif err != nil {")
        lines.append("\t\tpanic(err)")
        lines.append("\t}")
        lines.append("\tdefer res.Body.Close()")
        lines.append("")
        lines.append("\tbody, err := io.ReadAll(res.Body)")
        lines.append("\tif err != nil {")
        lines.append("\t\tpanic(err)")
        lines.append("\t}")
        lines.append("\tfmt.Println(string(body))")
        lines.append("}")
        return lines.joined(separator: "\n")
    }
}
