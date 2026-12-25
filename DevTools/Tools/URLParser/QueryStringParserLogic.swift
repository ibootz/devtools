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
        if let hashIndex = rest.firstIndex(of: "#") {
            fragment = String(rest[rest.index(after: hashIndex)...])
            rest = String(rest[..<hashIndex])
        }

        // 2. 查询串（? 之后、# 之前）
        var rawQuery: String? = nil
        if let queryIndex = rest.firstIndex(of: "?") {
            rawQuery = String(rest[rest.index(after: queryIndex)...])
            rest = String(rest[..<queryIndex])
        }

        var scheme: String? = nil
        var username: String? = nil
        var password: String? = nil
        var host: String? = nil
        var port: Int? = nil
        var path = ""

        if let schemeRange = rest.range(of: "://") {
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
            // 没有协议头：识别纯查询串（如 a=1&b=2），其余按相对路径处理
            if rawQuery == nil && !rest.hasPrefix("/") && rest.contains("=") && !rest.contains("/") {
                rawQuery = rest
                rest = ""
            }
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
        for part in query.split(separator: "&", omittingEmptySubsequences: true) {
            let segment = String(part)
            let rawName: String
            let rawValue: String
            if let equalIndex = segment.firstIndex(of: "=") {
                rawName = String(segment[..<equalIndex])
                rawValue = String(segment[segment.index(after: equalIndex)...])
            } else {
                rawName = segment
                rawValue = ""
            }
            let name = options.decode ? percentDecode(rawName, plusAsSpace: options.plusAsSpace) : rawName
            let value = options.decode ? percentDecode(rawValue, plusAsSpace: options.plusAsSpace) : rawValue
            items.append(QueryItem(name: name, value: value))
        }
        return items
    }

    /// 按 key 分组：保持 key 首次出现的顺序，每个 key 下的值保持原顺序。
    static func group(_ items: [QueryItem]) -> [GroupedQueryItem] {
        var order: [String] = []
        var valuesByName: [String: [String]] = [:]
        for item in items {
            if valuesByName[item.name] == nil {
                order.append(item.name)
                valuesByName[item.name] = []
            }
            var values = valuesByName[item.name] ?? []
            values.append(item.value)
            valuesByName[item.name] = values
        }
        return order.map { GroupedQueryItem(name: $0, values: valuesByName[$0] ?? []) }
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
        let members: [OrderedJSONMember] = [
            optionalStringMember("scheme", parsed.scheme),
            optionalStringMember("username", parsed.username),
            optionalStringMember("password", parsed.password),
            optionalStringMember("host", parsed.host),
            OrderedJSONMember(key: "port", value: parsed.port.map { .number(String($0)) } ?? .null),
            OrderedJSONMember(key: "path", value: .string(parsed.path)),
            optionalStringMember("fragment", parsed.fragment),
            OrderedJSONMember(key: "query", value: .object(parsed.groupedQuery.map { group in
                OrderedJSONMember(key: group.name, value: .array(group.values.map { .string($0) }))
            })),
            OrderedJSONMember(key: "queryItems", value: .array(parsed.queryItems.map { item in
                .object([
                    OrderedJSONMember(key: "name", value: .string(item.name)),
                    OrderedJSONMember(key: "value", value: .string(item.value)),
                ])
            })),
        ]
        return OrderedJSONWriter.serialize(.object(members), pretty: prettyPrinted)
    }

    // MARK: - 内部工具

    private static func optionalStringMember(_ key: String, _ value: String?) -> OrderedJSONMember {
        if let value {
            return OrderedJSONMember(key: key, value: .string(value))
        }
        return OrderedJSONMember(key: key, value: .null)
    }

    private static func splitAuthorityAndPath(_ text: String) -> (authority: String, path: String) {
        if let slashIndex = text.firstIndex(of: "/") {
            return (String(text[..<slashIndex]), String(text[slashIndex...]))
        }
        return (text, "")
    }

    private static func parseAuthority(
        _ authority: String,
        options: Options
    ) throws -> (username: String?, password: String?, host: String?, port: Int?) {
        var hostPort = authority
        var username: String? = nil
        var password: String? = nil

        if let atIndex = authority.firstIndex(of: "@") {
            let userinfo = String(authority[..<atIndex])
            hostPort = String(authority[authority.index(after: atIndex)...])
            if let colonIndex = userinfo.firstIndex(of: ":") {
                let rawUser = String(userinfo[..<colonIndex])
                let rawPass = String(userinfo[userinfo.index(after: colonIndex)...])
                username = options.decode ? percentDecode(rawUser, plusAsSpace: false) : rawUser
                password = options.decode ? percentDecode(rawPass, plusAsSpace: false) : rawPass
            } else {
                username = options.decode ? percentDecode(userinfo, plusAsSpace: false) : userinfo
            }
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
        } else if let colonIndex = hostPort.lastIndex(of: ":") {
            let hostPart = String(hostPort[..<colonIndex])
            let portPart = String(hostPort[hostPort.index(after: colonIndex)...])
            if portPart.isEmpty {
                host = hostPart.isEmpty ? nil : hostPart.lowercased()
            } else {
                port = try validatedPort(portPart)
                host = hostPart.isEmpty ? nil : hostPart.lowercased()
            }
        } else {
            host = hostPort.isEmpty ? nil : hostPort.lowercased()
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
