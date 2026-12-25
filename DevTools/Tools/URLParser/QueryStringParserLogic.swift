import Foundation

enum QueryStringParserError: LocalizedError, Equatable {
    case emptyInput
    case invalidScheme(String)
    case invalidHost(String)
    case invalidPort(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "URL 输入为空"
        case .invalidScheme(let scheme):
            return "无效的协议名：'\(scheme)'"
        case .invalidHost(let host):
            return "无效的主机：'\(host)'"
        case .invalidPort(let port):
            return "无效的端口：'\(port)'（须为 0–65535 的整数）"
        }
    }
}

/// URL 与查询参数解析器：
/// - 解析 scheme、userinfo（username/password）、host、port、path、fragment 与查询参数；
/// - 支持完整 URL、协议相对 URL（//host/path）、相对路径与纯查询串（a=1&b=2）；
/// - 查询参数保留顺序与重复 key，同时提供按 key 分组的视图；
/// - 可选百分号解码，以及解码时是否把 `+` 当作空格；
/// - 非法的百分号序列按字面保留（宽松处理），不崩溃。
enum QueryStringParserLogic {
    struct Options: Equatable {
        var decode: Bool
        var plusAsSpace: Bool

        init(decode: Bool = true, plusAsSpace: Bool = true) {
            self.decode = decode
            self.plusAsSpace = plusAsSpace
        }
    }

    struct QueryItem: Equatable {
        let name: String
        let value: String
    }

    struct GroupedQueryItem: Equatable {
        let name: String
        let values: [String]
    }

    struct ParsedURL: Equatable {
        let scheme: String?
        let username: String?
        let password: String?
        let host: String?
        let port: Int?
        let path: String
        let fragment: String?
        let rawQuery: String?
        let queryItems: [QueryItem]
        let groupedQuery: [GroupedQueryItem]
    }

    // MARK: - 解析

    static func parse(_ input: String, options: Options = Options()) throws -> ParsedURL {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw QueryStringParserError.emptyInput }
        var rest = trimmed

        // 1. 片段（# 之后全部算 fragment，里面可以再出现 ?）
        var fragment: String? = nil
        if let parts = split(rest, at: "#") {
            rest = parts.before
            fragment = parts.after
        }

        // 2. 查询串（? 之后、# 之前）；整段就是查询串时，值里可以有未编码的 / 与 ?
        var rawQuery: String? = nil
        if isBareQuery(rest) {
            rawQuery = rest
            rest = ""
        } else if let parts = split(rest, at: "?") {
            rest = parts.before
            rawQuery = parts.after
        }

        var scheme: String? = nil
        var username: String? = nil
        var password: String? = nil
        var host: String? = nil
        var port: Int? = nil
        var path = ""

        // 「://」之前出现过 / 时它属于路径，例如 /go/https://example.com
        if let schemeRange = rest.range(of: "://", options: .literal),
           !rest[..<schemeRange.lowerBound].unicodeScalars.contains("/") {
            let schemePart = String(rest[..<schemeRange.lowerBound])
            guard isValidScheme(schemePart) else {
                throw QueryStringParserError.invalidScheme(schemePart)
            }
            scheme = schemePart.lowercased()
            let afterScheme = String(rest[schemeRange.upperBound...])
            let (authority, pathPart) = splitAuthorityAndPath(afterScheme)
            let authorityParts = try parseAuthority(authority, options: options)
            username = authorityParts.username
            password = authorityParts.password
            host = authorityParts.host
            port = authorityParts.port
            path = pathPart
        } else if rest.hasPrefix("//") {
            // 协议相对 URL：//host/path
            let afterScheme = String(rest.dropFirst(2))
            let (authority, pathPart) = splitAuthorityAndPath(afterScheme)
            let authorityParts = try parseAuthority(authority, options: options)
            username = authorityParts.username
            password = authorityParts.password
            host = authorityParts.host
            port = authorityParts.port
            path = pathPart
        } else {
            path = rest
        }

        var items: [QueryItem] = []
        if let rawQuery {
            items = parseQuery(rawQuery, options: options)
        }
        let grouped = group(items)

        return ParsedURL(
            scheme: scheme,
            username: username,
            password: password,
            host: host,
            port: port,
            path: path,
            fragment: fragment,
            rawQuery: rawQuery,
            queryItems: items,
            groupedQuery: grouped
        )
    }

    // MARK: - 查询串

    /// 解析查询串（不含前导 `?`）。保留顺序与重复 key；没有 `=` 的段 value 为空字符串。
    static func parseQuery(_ query: String, options: Options = Options()) -> [QueryItem] {
        var items: [QueryItem] = []
        for part in query.unicodeScalars.split(separator: "&", omittingEmptySubsequences: true) {
            let segment = String(part)
            let (rawName, rawValue) = split(segment, at: "=") ?? (segment, "")
            let name = options.decode ? percentDecode(rawName, plusAsSpace: options.plusAsSpace) : rawName
            let value = options.decode ? percentDecode(rawValue, plusAsSpace: options.plusAsSpace) : rawValue
            items.append(QueryItem(name: name, value: value))
        }
        return items
    }

    /// 按 key 分组：保持 key 首次出现的顺序，每个 key 下的值保持原顺序。
    /// key 按 UTF-8 字节比较：`String ==` 会把 NFC 与 NFD 写法合成一组。
    static func group(_ items: [QueryItem]) -> [GroupedQueryItem] {
        var groups: [(name: String, values: [String])] = []
        var positions: [[UInt8]: Int] = [:]
        for item in items {
            let key = Array(item.name.utf8)
            if let position = positions[key] {
                groups[position].values.append(item.value)
            } else {
                positions[key] = groups.count
                groups.append((name: item.name, values: [item.value]))
            }
        }
        return groups.map { GroupedQueryItem(name: $0.name, values: $0.values) }
    }

    /// 百分号解码；`plusAsSpace` 为 true 时把 `+` 解成空格。非法的 `%XX` 按字面保留。
    static func percentDecode(_ text: String, plusAsSpace: Bool = true) -> String {
        let bytes = Array(text.utf8)
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x2B && plusAsSpace {
                result.append(0x20)
                index += 1
            } else if byte == 0x25, index + 2 < bytes.count,
                      let high = hexValue(bytes[index + 1]), let low = hexValue(bytes[index + 2]) {
                result.append((high << 4) | low)
                index += 3
            } else {
                result.append(byte)
                index += 1
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    // MARK: - 结构化 JSON

    static func json(_ parsed: ParsedURL, prettyPrinted: Bool = true) -> String {
        let members: [JSONMember] = [
            optionalStringMember("scheme", parsed.scheme),
            optionalStringMember("username", parsed.username),
            optionalStringMember("password", parsed.password),
            optionalStringMember("host", parsed.host),
            JSONMember(key: "port", value: parsed.port.map { .number(String($0)) } ?? .null),
            JSONMember(key: "path", value: .string(parsed.path)),
            optionalStringMember("fragment", parsed.fragment),
            JSONMember(key: "query", value: .object(parsed.groupedQuery.map { group in
                JSONMember(key: group.name, value: .array(group.values.map { .string($0) }))
            })),
            JSONMember(key: "queryItems", value: .array(parsed.queryItems.map { item in
                .object([
                    JSONMember(key: "name", value: .string(item.name)),
                    JSONMember(key: "value", value: .string(item.value)),
                ])
            })),
        ]
        return JSONDocument.serialize(.object(members), indent: prettyPrinted ? "  " : nil)
    }

    // MARK: - 内部工具

    private static func optionalStringMember(_ key: String, _ value: String?) -> JSONMember {
        if let value {
            return JSONMember(key: key, value: .string(value))
        }
        return JSONMember(key: key, value: .null)
    }

    /// 在第一个分隔符处切成两段（不含分隔符）；没有分隔符时返回 nil。
    /// 按标量查找：按 Character 查找时，分隔符会与其后的组合字符并成一个字符而认不出来。
    private static func split(_ text: String, at separator: Unicode.Scalar) -> (before: String, after: String)? {
        let scalars = text.unicodeScalars
        guard let index = scalars.firstIndex(of: separator) else { return nil }
        return (String(scalars[..<index]), String(scalars[scalars.index(after: index)...]))
    }

    /// 同上，但在最后一个分隔符处切。
    private static func splitLast(_ text: String, at separator: Unicode.Scalar) -> (before: String, after: String)? {
        let scalars = text.unicodeScalars
        guard let index = scalars.lastIndex(of: separator) else { return nil }
        return (String(scalars[..<index]), String(scalars[scalars.index(after: index)...]))
    }

    /// 整段文本是否为不带前导 `?` 的查询串，如 a=1&b=2、next=/home、url=https://example.com/?x=1。
    private static func isBareQuery(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            switch scalar {
            case "=":
                // 「=」之后又有 ? 时，只有值本身是完整 URL 才算查询串，否则 = 属于路径。
                guard let mark = split(text, at: "?") else { return true }
                return mark.before.range(of: "://", options: .literal) != nil
            case "/", "?":
                return false
            default:
                continue
            }
        }
        return false
    }

    private static func splitAuthorityAndPath(_ text: String) -> (authority: String, path: String) {
        guard let parts = split(text, at: "/") else { return (text, "") }
        return (parts.before, "/" + parts.after)
    }

    private static func parseAuthority(
        _ authority: String,
        options: Options
    ) throws -> (username: String?, password: String?, host: String?, port: Int?) {
        var hostPort = authority
        var username: String? = nil
        var password: String? = nil

        // 密码里可能有未编码的 @，主机里不会有，所以取最后一个（与浏览器一致）。
        if let parts = splitLast(authority, at: "@") {
            hostPort = parts.after
            let userinfo = split(parts.before, at: ":")
            let rawUser = userinfo?.before ?? parts.before
            username = options.decode ? percentDecode(rawUser, plusAsSpace: false) : rawUser
            password = userinfo.map { options.decode ? percentDecode($0.after, plusAsSpace: false) : $0.after }
        }

        var host: String? = nil
        var port: Int? = nil

        if hostPort.hasPrefix("[") {
            // IPv6 字面量：[::1]:8080
            guard let closeIndex = hostPort.firstIndex(of: "]") else {
                throw QueryStringParserError.invalidHost(hostPort)
            }
            let content = String(hostPort[hostPort.index(after: hostPort.startIndex)..<closeIndex])
            let afterClose = String(hostPort[hostPort.index(after: closeIndex)...])
            host = content.isEmpty ? nil : content.lowercased()
            if afterClose.isEmpty {
                port = nil
            } else if afterClose.hasPrefix(":") {
                let portText = String(afterClose.dropFirst())
                if !portText.isEmpty {
                    port = try validatedPort(portText)
                }
            } else {
                throw QueryStringParserError.invalidHost(hostPort)
            }
        } else {
            let parts = splitLast(hostPort, at: ":")
            let hostPart = parts?.before ?? hostPort
            // IPv6 地址必须写在方括号里，否则分不清末段是不是端口。
            guard !hostPart.unicodeScalars.contains(":") else {
                throw QueryStringParserError.invalidHost(hostPort)
            }
            if let portText = parts?.after, !portText.isEmpty {
                port = try validatedPort(portText)
            }
            host = hostPart.isEmpty ? nil : hostPart.lowercased()
        }

        return (username, password, host, port)
    }

    private static func validatedPort(_ text: String) throws -> Int {
        let allDigits = !text.isEmpty && text.allSatisfy { $0 >= "0" && $0 <= "9" }
        guard allDigits, let value = Int(text), value >= 0, value <= 65535 else {
            throw QueryStringParserError.invalidPort(text)
        }
        return value
    }

    private static func isValidScheme(_ text: String) -> Bool {
        guard let first = text.first, first.isASCII, first.isLetter else { return false }
        for c in text.dropFirst() {
            guard c.isASCII else { return false }
            let ok = c.isLetter || c.isNumber || c == "+" || c == "-" || c == "."
            if !ok { return false }
        }
        return true
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30
        case 0x41...0x46: return byte - 0x41 + 10
        case 0x61...0x66: return byte - 0x61 + 10
        default: return nil
        }
    }
}
