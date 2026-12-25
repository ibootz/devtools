import Foundation

/// 逐个读取 cURL 参数并累积成请求。各选项的含义以 curl 8.7.1 实际发出的请求为准。
struct CurlArguments {
    /// `-A`、`-b` 等选项设置的头不是 explicit，会被同名的 `-H` 取代，与先后无关。
    private struct Header {
        var header: CurlHeader
        var isExplicit: Bool
        var name: String { header.name.lowercased() }
    }

    private var method: String?
    private var url: String?
    private var headers: [Header] = []
    /// `-H 'Name:'` 表示不发送该头，包括 curl 自动添加的。
    private var suppressedHeaders: Set<String> = []
    private var bodyParts: [CurlBodyPart] = []
    private var queryParts: [String] = []
    private var formFields: [CurlFormField] = []
    private var uploadPath: String?
    private var username: String?
    private var password: String?
    private var isHead = false
    private var isGet = false
    private var isJSON = false
    private var compressed = false
    private var insecure = false
    private var followRedirects = false

    // MARK: - 读取

    mutating func read(_ tokens: ArraySlice<String>) throws {
        var rest = tokens
        while let token = rest.popFirst() {
            if token == "--" {
                if let next = rest.first, url == nil { url = next }
                return
            }
            if token == "--next" { return }
            if token.hasPrefix("--") {
                try readLong(token, rest: &rest)
            } else if token.hasPrefix("-") {
                guard try readShort(token, rest: &rest) else { return }
            } else if url == nil {
                url = token
            }
        }
    }

    private mutating func readLong(_ token: String, rest: inout ArraySlice<String>) throws {
        if Self.longOptionsWithValue.contains(token) {
            guard let value = rest.popFirst() else { throw CurlParseError.missingOptionValue(token) }
            apply(token, value: value)
        } else if let inline = CurlToCodeLogic.parseFormString(token), Self.longOptionsWithValue.contains(inline.name) {
            apply(inline.name, value: inline.value)
        } else {
            apply(flag: token)
        }
    }

    /// 短选项可以连写：开关可接任意多个，带值的选项把余下部分（或下一个参数）当作值。
    /// 遇到 `-:`（即 `--next`）返回 false。
    private mutating func readShort(_ token: String, rest: inout ArraySlice<String>) throws -> Bool {
        var letters = token.unicodeScalars.dropFirst()
        while let letter = letters.popFirst() {
            if letter == ":" { return false }
            guard Self.shortOptionsWithValue.unicodeScalars.contains(letter) else {
                if let long = Self.shortFlags[letter] { apply(flag: long) }
                continue
            }
            let value: String
            if !letters.isEmpty {
                value = String(letters)
            } else if let next = rest.popFirst() {
                value = next
            } else {
                throw CurlParseError.missingOptionValue("-\(letter)")
            }
            if let long = Self.shortNames[letter] { apply(long, value: value) }
            return true
        }
        return true
    }

    private mutating func apply(flag: String) {
        switch flag {
        case "--head": isHead = true
        case "--get": isGet = true
        case "--compressed": compressed = true
        case "--insecure": insecure = true
        case "--location", "--location-trusted": followRedirects = true
        default: break
        }
    }

    private mutating func apply(_ option: String, value: String) {
        switch option {
        case "--request":
            method = value.uppercased()
        case "--url":
            url = value
        case "--header":
            addHeader(value)
        case "--data", "--data-ascii":
            addData(value, fileEncoding: .strippingNewlines)
        case "--data-binary":
            addData(value, fileEncoding: .raw)
        case "--data-raw":
            addBody(CurlBodyPart(text: value, isFile: false))
        case "--data-urlencode":
            addURLEncodedData(value)
        case "--json":
            isJSON = true
            addData(value, fileEncoding: .raw, separator: "")
        case "--url-query":
            queryParts.append(value.hasPrefix("+") ? String(value.dropFirst()) : CurlToCodeLogic.encodeDataURLEncode(value))
        case "--form":
            if let field = CurlToCodeLogic.parseFormField(value) { formFields.append(field) }
        case "--form-string":
            if let field = CurlToCodeLogic.parseFormString(value) { formFields.append(field) }
        case "--upload-file":
            uploadPath = value
        case "--user":
            let parts = value.unicodeScalars.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            username = String(parts[0])
            password = parts.count > 1 ? String(parts[1]) : ""
        case "--user-agent":
            if value.isEmpty { suppressedHeaders.insert("user-agent") }
            setHeader("User-Agent", value)
        case "--cookie":
            // 不含等号的值是 Cookie 文件名。
            guard value.unicodeScalars.contains("=") else { break }
            let existing = headers.first { !$0.isExplicit && $0.name == "cookie" }?.header.value
            setHeader("Cookie", existing.map { $0 + "; " + value } ?? value)
        case "--referer":
            setHeader("Referer", value.hasSuffix(";auto") ? String(value.dropLast(5)) : value)
        case "--oauth2-bearer":
            setHeader("Authorization", "Bearer " + value)
        case "--range":
            setHeader("Range", "bytes=" + value)
        default:
            break
        }
    }

    // MARK: - 请求头

    private mutating func addHeader(_ raw: String) {
        guard let header = CurlToCodeLogic.parseHeader(raw) else { return }
        if header.value.isEmpty, raw.unicodeScalars.contains(":") {
            suppressedHeaders.insert(header.name.lowercased())
        } else {
            headers.append(Header(header: header, isExplicit: true))
        }
    }

    private mutating func setHeader(_ name: String, _ value: String) {
        let header = Header(header: CurlHeader(name: name, value: value), isExplicit: false)
        if let index = headers.firstIndex(where: { !$0.isExplicit && $0.name == header.name }) {
            headers[index] = header
        } else {
            headers.append(header)
        }
    }

    // MARK: - 请求体

    private mutating func addData(_ value: String, fileEncoding: CurlBodyPart.Encoding, separator: String = "&") {
        if value.hasPrefix("@"), value != "@" {
            addBody(CurlBodyPart(text: String(value.dropFirst()), isFile: true, encoding: fileEncoding), separator: separator)
        } else {
            addBody(CurlBodyPart(text: value, isFile: false), separator: separator)
        }
    }

    /// `name@file` 与 `@file` 编码的是文件内容，其余形式编码字面值。
    private mutating func addURLEncodedData(_ value: String) {
        let scalars = value.unicodeScalars
        guard !scalars.contains("="), let at = scalars.firstIndex(of: "@") else {
            return addBody(CurlBodyPart(text: CurlToCodeLogic.encodeDataURLEncode(value), isFile: false))
        }
        let name = String(scalars[..<at])
        let file = CurlBodyPart(text: String(scalars[scalars.index(after: at)...]), isFile: true, encoding: .urlEncoded)
        if name.isEmpty {
            addBody(file)
        } else {
            addBody(CurlBodyPart(text: name + "=", isFile: false))
            bodyParts.append(file)
        }
    }

    /// 已有内容时先补分隔符，与 curl 一致。
    private mutating func addBody(_ part: CurlBodyPart, separator: String = "&") {
        if bodyParts.contains(where: { $0.isFile || !$0.text.isEmpty }), !separator.isEmpty {
            bodyParts.append(CurlBodyPart(text: separator, isFile: false))
        }
        bodyParts.append(part)
    }

    /// 相邻的字面文本并成一段。
    private static func merged(_ parts: [CurlBodyPart]) -> [CurlBodyPart] {
        var result: [CurlBodyPart] = []
        for part in parts {
            if let last = result.last, !last.isFile, !part.isFile {
                result[result.count - 1].text += part.text
            } else {
                result.append(part)
            }
        }
        return result
    }

    // MARK: - 汇总

    func request() throws -> CurlRequest {
        guard var finalURL = url?.trimmingCharacters(in: .whitespacesAndNewlines), !finalURL.isEmpty else {
            throw CurlParseError.missingURL
        }
        guard let components = URLComponents(string: finalURL),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else {
            throw CurlParseError.invalidURL(finalURL)
        }

        var body: String?
        var fileParts: [CurlBodyPart] = []
        var query = queryParts
        let hasData = formFields.isEmpty && !bodyParts.isEmpty
        if hasData, isGet {
            // 查询串写在 URL 里，没法在运行时再读文件，保留 @path 原文。
            query.insert(bodyParts.map { $0.isFile ? "@" + $0.text : $0.text }.joined(), at: 0)
        } else if hasData {
            let parts = Self.merged(bodyParts)
            if parts.contains(where: \.isFile) { fileParts = parts } else { body = parts[0].text }
        } else if formFields.isEmpty, let uploadPath {
            fileParts = [CurlBodyPart(text: uploadPath, isFile: true)]
            if finalURL.hasSuffix("/") {
                finalURL += CurlToCodeLogic.percentEncode((uploadPath as NSString).lastPathComponent)
            }
        }
        finalURL = CurlToCodeLogic.appendQuery(query.joined(separator: "&"), to: finalURL)
        let hasDataBody = hasData && !isGet

        let explicit = Set(headers.filter(\.isExplicit).map(\.name))
        var finalHeaders = headers
            .filter { $0.isExplicit || !(explicit.contains($0.name) || suppressedHeaders.contains($0.name)) }
            .map(\.header)
        if !formFields.isEmpty {
            // 手写的 multipart 头没有 boundary，curl 会换成带 boundary 的，各语言的库也会自己生成。
            finalHeaders.removeAll {
                $0.name.lowercased() == "content-type" && $0.value.lowercased().hasPrefix("multipart/form-data")
            }
        }
        var knownNames = suppressedHeaders.union(finalHeaders.map { $0.name.lowercased() })
        func addDefault(_ name: String, _ value: String) {
            if knownNames.insert(name.lowercased()).inserted {
                finalHeaders.append(CurlHeader(name: name, value: value))
            }
        }
        if isJSON {
            addDefault("Content-Type", "application/json")
            addDefault("Accept", "application/json")
        } else if hasDataBody {
            addDefault("Content-Type", "application/x-www-form-urlencoded")
        }
        if compressed { addDefault("Accept-Encoding", "gzip, deflate") }

        let defaultMethod: String
        if isHead {
            defaultMethod = "HEAD"
        } else if !formFields.isEmpty || hasDataBody {
            defaultMethod = "POST"
        } else {
            defaultMethod = fileParts.isEmpty ? "GET" : "PUT"
        }
        // 自带 Authorization 头时 curl 不再发送 -u 的凭证。
        let usesBasicAuth = !knownNames.contains("authorization")

        return CurlRequest(
            method: method ?? defaultMethod,
            url: finalURL,
            headers: finalHeaders,
            body: body,
            formFields: formFields,
            username: usesBasicAuth ? username : nil,
            password: usesBasicAuth ? password : nil,
            followRedirects: followRedirects,
            compressed: compressed,
            insecure: insecure,
            bodyParts: fileParts
        )
    }

    // MARK: - 选项表

    /// 影响请求的带值短选项；其余带值短选项只需跳过它的值。
    private static let shortNames: [Unicode.Scalar: String] = [
        "X": "--request", "H": "--header", "d": "--data", "F": "--form", "u": "--user", "A": "--user-agent",
        "b": "--cookie", "e": "--referer", "r": "--range", "T": "--upload-file",
    ]
    private static let shortFlags: [Unicode.Scalar: String] = [
        "I": "--head", "G": "--get", "k": "--insecure", "L": "--location",
    ]
    private static let shortOptionsWithValue = "XHdFuAberTcCDEKmoPQtUwxyYz"

    /// 取自 `curl --help all`。漏列的选项会把它的值误当成 URL。
    private static let longOptionsWithValue: Set<String> = [
        "--abstract-unix-socket", "--alt-svc", "--aws-sigv4", "--cacert", "--capath", "--cert", "--cert-type",
        "--ciphers", "--config", "--connect-timeout", "--connect-to", "--continue-at", "--cookie", "--cookie-jar",
        "--create-file-mode", "--crlfile", "--curves", "--data", "--data-ascii", "--data-binary", "--data-raw",
        "--data-urlencode", "--delegation", "--dns-interface", "--dns-ipv4-addr", "--dns-ipv6-addr", "--dns-servers",
        "--doh-url", "--dump-header", "--ech", "--egd-file", "--engine", "--etag-compare", "--etag-save",
        "--expect100-timeout", "--form", "--form-string", "--ftp-account", "--ftp-alternative-to-user",
        "--ftp-method", "--ftp-port", "--ftp-ssl-ccc-mode", "--happy-eyeballs-timeout-ms", "--haproxy-clientip",
        "--header", "--hostpubmd5", "--hostpubsha256", "--hsts", "--interface", "--ip-tos", "--ipfs-gateway",
        "--json", "--keepalive-cnt", "--keepalive-time", "--key", "--key-type", "--krb", "--libcurl", "--limit-rate",
        "--local-port", "--login-options", "--mail-auth", "--mail-from", "--mail-rcpt", "--max-filesize",
        "--max-redirs", "--max-time", "--netrc-file", "--noproxy", "--oauth2-bearer", "--output", "--output-dir",
        "--parallel-max", "--pass", "--pinnedpubkey", "--preproxy", "--proto", "--proto-default", "--proto-redir",
        "--proxy", "--proxy-cacert", "--proxy-capath", "--proxy-cert", "--proxy-cert-type", "--proxy-ciphers",
        "--proxy-crlfile", "--proxy-header", "--proxy-key", "--proxy-key-type", "--proxy-pass",
        "--proxy-pinnedpubkey", "--proxy-service-name", "--proxy-tls13-ciphers", "--proxy-tlsauthtype",
        "--proxy-tlspassword", "--proxy-tlsuser", "--proxy-user", "--proxy1.0", "--pubkey", "--quote",
        "--random-file", "--range", "--rate", "--referer", "--request", "--request-target", "--resolve", "--retry",
        "--retry-delay", "--retry-max-time", "--sasl-authzid", "--service-name", "--socks4", "--socks4a", "--socks5",
        "--socks5-gssapi-service", "--socks5-hostname", "--speed-limit", "--speed-time", "--stderr",
        "--telnet-option", "--tftp-blksize", "--time-cond", "--tls-max", "--tls13-ciphers", "--tlsauthtype",
        "--tlspassword", "--tlsuser", "--trace", "--trace-ascii", "--trace-config", "--unix-socket", "--upload-file",
        "--url", "--url-query", "--user", "--user-agent", "--variable", "--vlan-priority", "--write-out",
    ]
}
