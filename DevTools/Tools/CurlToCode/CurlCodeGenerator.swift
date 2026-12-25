import Foundation

extension CurlToCodeLogic {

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

    // MARK: 各语言共用

    /// 同名头合并成一个：Swift、Python、JavaScript 的写法一个名字只能带一个值。
    private static func mergedHeaders(_ headers: [CurlHeader]) -> [CurlHeader] {
        var result: [CurlHeader] = []
        var positions: [String: Int] = [:]
        for header in headers {
            let name = header.name.lowercased()
            if let position = positions[name] {
                result[position].value += (name == "cookie" ? "; " : ", ") + header.value
            } else {
                positions[name] = result.count
                result.append(header)
            }
        }
        return result
    }

    /// multipart 头里的名字按 HTML 规范转义，与 curl 一致。
    private static func dispositionValue(_ text: String) -> String {
        text.replacingOccurrences(of: "\"", with: "%22", options: .literal)
            .replacingOccurrences(of: "\r", with: "%0D", options: .literal)
            .replacingOccurrences(of: "\n", with: "%0A", options: .literal)
    }

    private static func isASCII(_ text: String) -> Bool { text.utf8.allSatisfy { $0 < 0x80 } }

    private static func basicToken(_ request: CurlRequest, user: String) -> String {
        Data("\(user):\(request.password ?? "")".utf8).base64EncodedString()
    }

    private static func sendsBodyWithGet(_ request: CurlRequest) -> Bool {
        (request.method == "GET" || request.method == "HEAD")
            && (request.body != nil || !request.bodyParts.isEmpty || !request.formFields.isEmpty)
    }

    // MARK: Swift

    private static func swiftExpression(_ part: CurlBodyPart) -> String {
        guard part.isFile else { return "Data(\(swiftLiteral(part.text)).utf8)" }
        let file = "try Data(contentsOf: URL(fileURLWithPath: \(swiftLiteral(part.text))))"
        switch part.encoding {
        case .raw:
            return file
        case .strippingNewlines:
            return file + ".filter { $0 != 0x0A && $0 != 0x0D }"
        case .urlEncoded:
            return "Data(try String(contentsOfFile: \(swiftLiteral(part.text)), encoding: .utf8)"
                + ".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!.utf8)"
        }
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
            var fileCount = 0
            for field in request.formFields {
                var disposition = "Content-Disposition: form-data; name=\"\(dispositionValue(field.name))\""
                if field.isFile || field.filename != nil {
                    disposition += "; filename=\"\(dispositionValue(field.filename ?? (field.value as NSString).lastPathComponent))\""
                }
                disposition += "\r\n"
                if let type = field.contentType { disposition += "Content-Type: \(type)\r\n" }
                let boundaryLine = "appendBody(\"--\\(boundary)\\r\\n\")"
                let dispositionLine = "appendBody(\(swiftLiteral(disposition + "\r\n")))"
                if field.isFile {
                    fileCount += 1
                    let suffix = fileCount == 1 ? "" : String(fileCount)
                    lines.append("let fileURL\(suffix) = URL(fileURLWithPath: \(swiftLiteral(field.value)))")
                    lines.append("let fileData\(suffix) = try Data(contentsOf: fileURL\(suffix))")
                    lines.append(boundaryLine)
                    lines.append(dispositionLine)
                    lines.append("body.append(fileData\(suffix))")
                    lines.append("appendBody(\"\\r\\n\")")
                } else {
                    lines.append(boundaryLine)
                    lines.append(dispositionLine)
                    lines.append("appendBody(\(swiftLiteral(field.value + "\r\n")))")
                }
            }
            lines.append("appendBody(\"--\\(boundary)--\\r\\n\")")
            lines.append("")
        }

        if request.bodyParts.count > 1 {
            lines.append("var body = Data()")
            for part in request.bodyParts {
                lines.append("body.append(\(swiftExpression(part)))")
            }
            lines.append("")
        }

        if sendsBodyWithGet(request) {
            lines.append("// Note: URLSession does not support a body with \(request.method).")
        }
        if request.insecure {
            lines.append("// Note: -k/--insecure was used; URLSession rejects self-signed certificates by default.")
            lines.append("// Configure a URLSessionDelegate to accept the server certificate if needed.")
        }
        lines.append("var request = URLRequest(url: URL(string: \(swiftLiteral(request.url)))!)")
        lines.append("request.httpMethod = \(swiftLiteral(request.method))")
        for header in mergedHeaders(request.headers) {
            lines.append("request.setValue(\(swiftLiteral(header.value)), forHTTPHeaderField: \(swiftLiteral(header.name)))")
        }
        if let user = request.username {
            lines.append("request.setValue(\(swiftLiteral("Basic \(basicToken(request, user: user))")), forHTTPHeaderField: \"Authorization\")")
        }
        if hasForms {
            lines.append("request.setValue(\"multipart/form-data; boundary=\\(boundary)\", forHTTPHeaderField: \"Content-Type\")")
            lines.append("request.httpBody = body")
        } else if let body = request.body {
            lines.append("request.httpBody = Data(\(swiftLiteral(body)).utf8)")
        } else if request.bodyParts.count > 1 {
            lines.append("request.httpBody = body")
        } else if let part = request.bodyParts.first {
            lines.append("request.httpBody = \(swiftExpression(part))")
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

    // MARK: Python

    /// 非 ASCII 文本显式编码：requests 会把 str 类型的凭证和请求头按 Latin-1 编码，遇到中文就抛异常。
    private static func pythonText(_ text: String) -> String {
        doubleQuotedLiteral(text) + (isASCII(text) ? "" : ".encode(\"utf-8\")")
    }

    private static func pythonExpression(_ part: CurlBodyPart) -> String {
        guard part.isFile else { return doubleQuotedLiteral(part.text) + ".encode(\"utf-8\")" }
        let file = "open(\(doubleQuotedLiteral(part.text)), \"rb\").read()"
        switch part.encoding {
        case .raw: return file
        case .strippingNewlines: return file + ".translate(None, b\"\\r\\n\")"
        case .urlEncoded: return "quote(\(file), safe=\"\").encode(\"ascii\")"
        }
    }

    /// `files` 参数里的一项：文本字段用不带文件名的元组表示。
    private static func pythonFormValue(_ field: CurlFormField) -> String {
        let content = field.isFile
            ? "open(\(doubleQuotedLiteral(field.value)), \"rb\")"
            : doubleQuotedLiteral(field.value)
        if field.isFile, field.filename == nil, field.contentType == nil { return content }
        let defaultName = field.isFile ? doubleQuotedLiteral((field.value as NSString).lastPathComponent) : "None"
        var items = [field.filename.map(doubleQuotedLiteral) ?? defaultName, content]
        if let type = field.contentType { items.append(doubleQuotedLiteral(type)) }
        return "(" + items.joined(separator: ", ") + ")"
    }

    /// 字典装不下同名字段，有重名时改用元组列表。
    private static func pythonMapping(_ variable: String, _ entries: [(name: String, value: String)]) -> [String] {
        guard Set(entries.map(\.name)).count < entries.count else {
            return ["\(variable) = {"] + entries.map { "    \(doubleQuotedLiteral($0.name)): \($0.value)," } + ["}"]
        }
        return ["\(variable) = ["] + entries.map { "    (\(doubleQuotedLiteral($0.name)), \($0.value))," } + ["]"]
    }

    private static func generatePython(_ request: CurlRequest) -> String {
        var lines: [String] = []
        let hasForms = !request.formFields.isEmpty
        lines.append("import requests")
        if request.bodyParts.contains(where: { $0.encoding == .urlEncoded }) {
            lines.append("from urllib.parse import quote")
        }
        lines.append("")
        lines.append("url = \(doubleQuotedLiteral(request.url))")
        var args: [String] = ["url"]
        if !request.headers.isEmpty {
            lines.append("headers = {")
            for header in mergedHeaders(request.headers) {
                lines.append("    \(doubleQuotedLiteral(header.name)): \(pythonText(header.value)),")
            }
            lines.append("}")
            args.append("headers=headers")
        }
        if hasForms {
            // 只有 data 而没有 files 时 requests 按 urlencoded 发送，所以没有文件时文本字段也放进 files。
            let hasFiles = request.formFields.contains(where: \.isFile)
            let isPlain: (CurlFormField) -> Bool = {
                hasFiles && !$0.isFile && $0.contentType == nil && $0.filename == nil
            }
            let data = request.formFields.filter(isPlain).map { (name: $0.name, value: doubleQuotedLiteral($0.value)) }
            let files = request.formFields.filter { !isPlain($0) }.map { (name: $0.name, value: pythonFormValue($0)) }
            if !data.isEmpty {
                lines += pythonMapping("data", data)
                args.append("data=data")
            }
            lines += pythonMapping("files", files)
            args.append("files=files")
        } else if let body = request.body {
            lines.append("data = \(pythonText(body))")
            args.append("data=data")
        } else if !request.bodyParts.isEmpty {
            lines.append("data = \(request.bodyParts.map(pythonExpression).joined(separator: " + "))")
            args.append("data=data")
        }
        lines.append("")

        if let user = request.username {
            args.append("auth=(\(pythonText(user)), \(pythonText(request.password ?? "")))")
        }
        if request.insecure {
            args.append("verify=False")
        }
        let method = request.method.lowercased()
        if method == "head", request.followRedirects {
            args.append("allow_redirects=True")
        }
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

    // MARK: JavaScript

    /// 注释里不能出现换行。
    private static func commentText(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
    }

    private static func javaScriptExpression(_ part: CurlBodyPart, fileIndex: Int) -> String {
        guard part.isFile else { return doubleQuotedLiteral(part.text) }
        let file = "fileInput.files[\(fileIndex)]"
        switch part.encoding {
        case .raw: return file
        case .strippingNewlines: return "(await \(file).text()).replace(/[\\r\\n]/g, \"\")"
        case .urlEncoded: return "encodeURIComponent(await \(file).text())"
        }
    }

    private static func generateJavaScript(_ request: CurlRequest) -> String {
        var lines: [String] = []
        let hasForms = !request.formFields.isEmpty
        if hasForms {
            lines.append("const formData = new FormData();")
            var fileIndex = 0
            for field in request.formFields {
                if field.isFile {
                    var value = "fileInput.files[\(fileIndex)]"
                    if let type = field.contentType {
                        let filename = field.filename ?? (field.value as NSString).lastPathComponent
                        value = "new File([\(value)], \(doubleQuotedLiteral(filename)), { type: \(doubleQuotedLiteral(type)) })"
                    } else if let filename = field.filename {
                        value += ", " + doubleQuotedLiteral(filename)
                    }
                    lines.append("formData.append(\(doubleQuotedLiteral(field.name)), \(value)); // file: \(commentText(field.value))")
                    fileIndex += 1
                } else {
                    lines.append("formData.append(\(doubleQuotedLiteral(field.name)), \(doubleQuotedLiteral(field.value)));")
                }
            }
            lines.append("")
        }
        var bodyExpressions: [String] = []
        var bodyFileCount = 0
        for part in request.bodyParts {
            bodyExpressions.append(javaScriptExpression(part, fileIndex: bodyFileCount))
            if part.isFile {
                lines.append("// fileInput.files[\(bodyFileCount)]: \(commentText(part.text))")
                bodyFileCount += 1
            }
        }
        if sendsBodyWithGet(request) {
            lines.append("// Note: fetch does not support a body with \(request.method).")
        }
        if request.insecure {
            lines.append("// Note: -k/--insecure is not supported by fetch; TLS verification depends on the runtime.")
        }
        var headerEntries: [String] = []
        for header in mergedHeaders(request.headers) {
            headerEntries.append("    \(doubleQuotedLiteral(header.name)): \(doubleQuotedLiteral(header.value)),")
        }
        if let user = request.username {
            let credentials = "\(user):\(request.password ?? "")"
            // btoa 只接受 Latin-1，其余字符直接给出编码结果。
            headerEntries.append(isASCII(credentials)
                ? "    \"Authorization\": \"Basic \" + btoa(\(doubleQuotedLiteral(credentials))),"
                : "    \"Authorization\": \"Basic \(basicToken(request, user: user))\",")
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
        } else if !bodyExpressions.isEmpty {
            let single = bodyExpressions.count == 1
            lines.append("  body: \(single ? bodyExpressions[0] : "new Blob([\(bodyExpressions.joined(separator: ", "))])"),")
        }
        lines.append("});")
        lines.append("const text = await response.text();")
        lines.append("console.log(text);")
        return lines.joined(separator: "\n")
    }

    // MARK: Go

    private static func goErrorCheck(indent: String) -> [String] {
        ["\(indent)if err != nil {", "\(indent)\tpanic(err)", "\(indent)}"]
    }

    /// 每个文件字段放进独立代码块，变量名才不会重复。
    private static func goFileField(_ field: CurlFormField) -> [String] {
        let filename = field.filename ?? (field.value as NSString).lastPathComponent
        var lines = ["\t{", "\t\tfile, err := os.Open(\(doubleQuotedLiteral(field.value)))"]
        lines += goErrorCheck(indent: "\t\t")
        lines.append("\t\tdefer file.Close()")
        if let type = field.contentType {
            let disposition = "form-data; name=\"\(dispositionValue(field.name))\"; filename=\"\(dispositionValue(filename))\""
            lines.append("\t\theader := textproto.MIMEHeader{}")
            lines.append("\t\theader.Set(\"Content-Disposition\", \(doubleQuotedLiteral(disposition)))")
            lines.append("\t\theader.Set(\"Content-Type\", \(doubleQuotedLiteral(type)))")
            lines.append("\t\tpart, err := writer.CreatePart(header)")
        } else {
            lines.append("\t\tpart, err := writer.CreateFormFile(\(doubleQuotedLiteral(field.name)), \(doubleQuotedLiteral(filename)))")
        }
        lines += goErrorCheck(indent: "\t\t")
        lines.append("\t\tif _, err := io.Copy(part, file); err != nil {")
        lines.append("\t\t\tpanic(err)")
        lines.append("\t\t}")
        lines.append("\t}")
        return lines
    }

    private static func goBodyParts(_ parts: [CurlBodyPart]) -> [String] {
        var lines = ["\tvar payload bytes.Buffer"]
        var fileCount = 0
        for part in parts {
            guard part.isFile else {
                lines.append("\tpayload.WriteString(\(doubleQuotedLiteral(part.text)))")
                continue
            }
            fileCount += 1
            let name = "data" + (fileCount == 1 ? "" : String(fileCount))
            lines.append("\t\(name), err := os.ReadFile(\(doubleQuotedLiteral(part.text)))")
            lines += goErrorCheck(indent: "\t")
            switch part.encoding {
            case .raw:
                lines.append("\tpayload.Write(\(name))")
            case .strippingNewlines:
                lines.append("\tpayload.WriteString(strings.NewReplacer(\"\\r\", \"\", \"\\n\", \"\").Replace(string(\(name))))")
            case .urlEncoded:
                lines.append("\tpayload.WriteString(url.QueryEscape(string(\(name))))")
            }
        }
        return lines
    }

    private static func generateGo(_ request: CurlRequest) -> String {
        let hasForms = !request.formFields.isEmpty
        var imports: Set<String> = ["fmt", "io", "net/http"]
        if request.insecure { imports.insert("crypto/tls") }

        var setup: [String] = []
        if request.insecure {
            setup.append("\ttransport := &http.Transport{")
            setup.append("\t\tTLSClientConfig: &tls.Config{InsecureSkipVerify: true},")
            setup.append("\t}")
            setup.append("\tclient := &http.Client{Transport: transport}")
            setup.append("")
        }

        let bodyArgument: String
        if hasForms {
            imports.formUnion(["bytes", "mime/multipart"])
            setup.append("\tvar buf bytes.Buffer")
            setup.append("\twriter := multipart.NewWriter(&buf)")
            for field in request.formFields {
                if field.isFile {
                    imports.insert("os")
                    if field.contentType != nil { imports.insert("net/textproto") }
                    setup += goFileField(field)
                } else {
                    setup.append("\t_ = writer.WriteField(\(doubleQuotedLiteral(field.name)), \(doubleQuotedLiteral(field.value)))")
                }
            }
            setup.append("\t_ = writer.Close()")
            setup.append("")
            bodyArgument = "&buf"
        } else if let body = request.body {
            imports.insert("strings")
            setup.append("\tpayload := strings.NewReader(\(doubleQuotedLiteral(body)))")
            setup.append("")
            bodyArgument = "payload"
        } else if !request.bodyParts.isEmpty {
            imports.formUnion(["bytes", "os"])
            if request.bodyParts.contains(where: { $0.encoding == .strippingNewlines }) { imports.insert("strings") }
            if request.bodyParts.contains(where: { $0.encoding == .urlEncoded }) { imports.insert("net/url") }
            setup += goBodyParts(request.bodyParts)
            setup.append("")
            bodyArgument = "&payload"
        } else {
            bodyArgument = "nil"
        }

        var lines: [String] = ["package main", "", "import ("]
        for name in imports.sorted() {
            lines.append("\t\"\(name)\"")
        }
        lines.append(")")
        lines.append("")
        lines.append("func main() {")
        lines += setup
        lines.append("\treq, err := http.NewRequest(\(doubleQuotedLiteral(request.method)), \(doubleQuotedLiteral(request.url)), \(bodyArgument))")
        lines.append("\tif err != nil {")
        lines.append("\t\tpanic(err)")
        lines.append("\t}")
        for header in request.headers {
            switch header.name.lowercased() {
            case "host":
                // net/http 忽略 Header 里的 Host。
                lines.append("\treq.Host = \(doubleQuotedLiteral(header.value))")
            case "accept-encoding" where request.compressed:
                // 手动设置后 net/http 不再自动解压；不设时它自己协商 gzip 并解压，正是 --compressed 的效果。
                continue
            default:
                lines.append("\treq.Header.Add(\(doubleQuotedLiteral(header.name)), \(doubleQuotedLiteral(header.value)))")
            }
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
