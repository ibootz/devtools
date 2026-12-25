import XCTest
@testable import DevTools

final class QueryStringParserTests: XCTestCase {

    func testFullURLParseAndGroup() throws {
        let url = "https://user:pass@example.com:8080/path/to/page?name=%E5%BC%A0%E4%B8%89&tag=a&tag=b&q=hello+world#section"
        let parsed = try QueryStringParserLogic.parse(url)

        XCTAssertEqual(parsed.scheme, "https")
        XCTAssertEqual(parsed.username, "user")
        XCTAssertEqual(parsed.password, "pass")
        XCTAssertEqual(parsed.host, "example.com")
        XCTAssertEqual(parsed.port, 8080)
        XCTAssertEqual(parsed.path, "/path/to/page")
        XCTAssertEqual(parsed.fragment, "section")
        XCTAssertEqual(parsed.rawQuery, "name=%E5%BC%A0%E4%B8%89&tag=a&tag=b&q=hello+world")
        XCTAssertEqual(parsed.queryItems, [
            QueryStringParserLogic.QueryItem(name: "name", value: "张三"),
            QueryStringParserLogic.QueryItem(name: "tag", value: "a"),
            QueryStringParserLogic.QueryItem(name: "tag", value: "b"),
            QueryStringParserLogic.QueryItem(name: "q", value: "hello world"),
        ])
        XCTAssertEqual(parsed.groupedQuery, [
            QueryStringParserLogic.GroupedQueryItem(name: "name", values: ["张三"]),
            QueryStringParserLogic.GroupedQueryItem(name: "tag", values: ["a", "b"]),
            QueryStringParserLogic.GroupedQueryItem(name: "q", values: ["hello world"]),
        ])
    }

    func testDecodeOptions() throws {
        let input = "?q=hello+world&p=a%20b"
        let defaultParsed = try QueryStringParserLogic.parse(input)
        XCTAssertEqual(defaultParsed.queryItems, [
            QueryStringParserLogic.QueryItem(name: "q", value: "hello world"),
            QueryStringParserLogic.QueryItem(name: "p", value: "a b"),
        ])

        let rawParsed = try QueryStringParserLogic.parse(input, options: .init(decode: false))
        XCTAssertEqual(rawParsed.queryItems, [
            QueryStringParserLogic.QueryItem(name: "q", value: "hello+world"),
            QueryStringParserLogic.QueryItem(name: "p", value: "a%20b"),
        ])

        let plusLiteral = try QueryStringParserLogic.parse(input, options: .init(decode: true, plusAsSpace: false))
        XCTAssertEqual(plusLiteral.queryItems, [
            QueryStringParserLogic.QueryItem(name: "q", value: "hello+world"),
            QueryStringParserLogic.QueryItem(name: "p", value: "a b"),
        ])

        XCTAssertEqual(QueryStringParserLogic.percentDecode("%E4%B8%AD%E6%96%87+%20x"), "中文  x")
        XCTAssertEqual(QueryStringParserLogic.percentDecode("%E4%B8%AD+%20x", plusAsSpace: false), "中+ x")
    }

    func testRepeatedKeysAndValueless() throws {
        let parsed = try QueryStringParserLogic.parse("?a=1&a=2&flag&empty=&a=3")
        XCTAssertEqual(parsed.queryItems, [
            QueryStringParserLogic.QueryItem(name: "a", value: "1"),
            QueryStringParserLogic.QueryItem(name: "a", value: "2"),
            QueryStringParserLogic.QueryItem(name: "flag", value: ""),
            QueryStringParserLogic.QueryItem(name: "empty", value: ""),
            QueryStringParserLogic.QueryItem(name: "a", value: "3"),
        ])
        XCTAssertEqual(parsed.groupedQuery, [
            QueryStringParserLogic.GroupedQueryItem(name: "a", values: ["1", "2", "3"]),
            QueryStringParserLogic.GroupedQueryItem(name: "flag", values: [""]),
            QueryStringParserLogic.GroupedQueryItem(name: "empty", values: [""]),
        ])

        let grouped = QueryStringParserLogic.group([
            QueryStringParserLogic.QueryItem(name: "a", value: "1"),
            QueryStringParserLogic.QueryItem(name: "b", value: "2"),
            QueryStringParserLogic.QueryItem(name: "a", value: "3"),
        ])
        XCTAssertEqual(grouped, [
            QueryStringParserLogic.GroupedQueryItem(name: "a", values: ["1", "3"]),
            QueryStringParserLogic.GroupedQueryItem(name: "b", values: ["2"]),
        ])
    }

    func testRelativeProtocolRelativeAndQueryOnly() throws {
        let relative = try QueryStringParserLogic.parse("/path?a=1")
        XCTAssertNil(relative.scheme)
        XCTAssertNil(relative.host)
        XCTAssertEqual(relative.path, "/path")
        XCTAssertEqual(relative.rawQuery, "a=1")
        XCTAssertEqual(relative.queryItems, [QueryStringParserLogic.QueryItem(name: "a", value: "1")])

        let protocolRelative = try QueryStringParserLogic.parse("//cdn.example.com/x?y=1")
        XCTAssertNil(protocolRelative.scheme)
        XCTAssertEqual(protocolRelative.host, "cdn.example.com")
        XCTAssertEqual(protocolRelative.path, "/x")
        XCTAssertEqual(protocolRelative.queryItems, [QueryStringParserLogic.QueryItem(name: "y", value: "1")])

        let queryOnly = try QueryStringParserLogic.parse("a=1&b=two")
        XCTAssertNil(queryOnly.scheme)
        XCTAssertNil(queryOnly.host)
        XCTAssertEqual(queryOnly.path, "")
        XCTAssertEqual(queryOnly.rawQuery, "a=1&b=two")
        XCTAssertEqual(queryOnly.queryItems, [
            QueryStringParserLogic.QueryItem(name: "a", value: "1"),
            QueryStringParserLogic.QueryItem(name: "b", value: "two"),
        ])

        let bare = try QueryStringParserLogic.parse("https://example.com")
        XCTAssertEqual(bare.path, "")
        XCTAssertNil(bare.port)
        XCTAssertNil(bare.rawQuery)
        XCTAssertNil(bare.fragment)
        XCTAssertTrue(bare.queryItems.isEmpty)

        let emptyQuery = try QueryStringParserLogic.parse("https://example.com/?")
        XCTAssertEqual(emptyQuery.path, "/")
        XCTAssertEqual(emptyQuery.rawQuery, "")
        XCTAssertTrue(emptyQuery.queryItems.isEmpty)
    }

    func testIPv6UserinfoAndCase() throws {
        let ipv6 = try QueryStringParserLogic.parse("http://[::1]:3000/api")
        XCTAssertEqual(ipv6.host, "::1")
        XCTAssertEqual(ipv6.port, 3000)
        XCTAssertEqual(ipv6.path, "/api")

        let credentials = try QueryStringParserLogic.parse("https://a%40b:p%3Ass@example.com/")
        XCTAssertEqual(credentials.username, "a@b")
        XCTAssertEqual(credentials.password, "p:ss")
        XCTAssertEqual(credentials.host, "example.com")

        let userOnly = try QueryStringParserLogic.parse("ftp://user@example.com/x")
        XCTAssertEqual(userOnly.username, "user")
        XCTAssertNil(userOnly.password)
        XCTAssertEqual(userOnly.host, "example.com")

        let upper = try QueryStringParserLogic.parse("HTTP://Example.COM:80")
        XCTAssertEqual(upper.scheme, "http")
        XCTAssertEqual(upper.host, "example.com")
        XCTAssertEqual(upper.port, 80)
        XCTAssertEqual(upper.path, "")

        let mixed = try QueryStringParserLogic.parse("HTTPS://WWW.Example.COM/Path")
        XCTAssertEqual(mixed.scheme, "https")
        XCTAssertEqual(mixed.host, "www.example.com")
        XCTAssertEqual(mixed.path, "/Path")
    }

    func testFragmentAndLenientPercentDecoding() throws {
        let fragment = try QueryStringParserLogic.parse("https://example.com/path#frag?not=query")
        XCTAssertEqual(fragment.path, "/path")
        XCTAssertEqual(fragment.fragment, "frag?not=query")
        XCTAssertNil(fragment.rawQuery)
        XCTAssertTrue(fragment.queryItems.isEmpty)

        let fragmentOnly = try QueryStringParserLogic.parse("#frag")
        XCTAssertEqual(fragmentOnly.path, "")
        XCTAssertEqual(fragmentOnly.fragment, "frag")

        let emptyFragment = try QueryStringParserLogic.parse("https://example.com/#")
        XCTAssertEqual(emptyFragment.fragment, "")

        let lenient = try QueryStringParserLogic.parse("?k=%ZZ&bad=%2&x=1")
        XCTAssertEqual(lenient.queryItems, [
            QueryStringParserLogic.QueryItem(name: "k", value: "%ZZ"),
            QueryStringParserLogic.QueryItem(name: "bad", value: "%2"),
            QueryStringParserLogic.QueryItem(name: "x", value: "1"),
        ])

        let encoded = try QueryStringParserLogic.parse("?%E5%90%8D=%E5%80%BC")
        XCTAssertEqual(encoded.queryItems, [QueryStringParserLogic.QueryItem(name: "名", value: "值")])
        XCTAssertEqual(QueryStringParserLogic.parseQuery(""), [])
    }

    func testErrors() throws {
        XCTAssertThrowsError(try QueryStringParserLogic.parse("")) { error in
            XCTAssertEqual(error as? QueryStringParserError, .emptyInput)
        }
        XCTAssertThrowsError(try QueryStringParserLogic.parse("   ")) { error in
            XCTAssertEqual(error as? QueryStringParserError, .emptyInput)
        }
        XCTAssertThrowsError(try QueryStringParserLogic.parse("http://example.com:99999/")) { error in
            XCTAssertEqual(error as? QueryStringParserError, .invalidPort("99999"))
        }
        XCTAssertThrowsError(try QueryStringParserLogic.parse("http://example.com:65536/")) { error in
            XCTAssertEqual(error as? QueryStringParserError, .invalidPort("65536"))
        }
        XCTAssertThrowsError(try QueryStringParserLogic.parse("http://example.com:abc/")) { error in
            XCTAssertEqual(error as? QueryStringParserError, .invalidPort("abc"))
        }
        XCTAssertThrowsError(try QueryStringParserLogic.parse("http://x:-1/")) { error in
            XCTAssertEqual(error as? QueryStringParserError, .invalidPort("-1"))
        }
        XCTAssertThrowsError(try QueryStringParserLogic.parse("ht tp://x/")) { error in
            XCTAssertEqual(error as? QueryStringParserError, .invalidScheme("ht tp"))
        }
        XCTAssertThrowsError(try QueryStringParserLogic.parse("1http://x/")) { error in
            XCTAssertEqual(error as? QueryStringParserError, .invalidScheme("1http"))
        }
        XCTAssertThrowsError(try QueryStringParserLogic.parse("http://[::1/path")) { error in
            XCTAssertEqual(error as? QueryStringParserError, .invalidHost("[::1"))
        }

        let maxPort = try QueryStringParserLogic.parse("http://example.com:65535/")
        XCTAssertEqual(maxPort.port, 65535)
    }

    func testJSONOutput() throws {
        let tiny = try QueryStringParserLogic.parse("https://example.com:443/a?x=1&x=2")
        let tinyExpected = #"{"scheme":"https","username":null,"password":null,"host":"example.com","port":443,"path":"/a","fragment":null,"query":{"x":["1","2"]},"queryItems":[{"name":"x","value":"1"},{"name":"x","value":"2"}]}"#
        XCTAssertEqual(QueryStringParserLogic.json(tiny, prettyPrinted: false), tinyExpected)

        let bare = try QueryStringParserLogic.parse("https://example.com")
        let bareExpected = #"{"scheme":"https","username":null,"password":null,"host":"example.com","port":null,"path":"","fragment":null,"query":{},"queryItems":[]}"#
        XCTAssertEqual(QueryStringParserLogic.json(bare, prettyPrinted: false), bareExpected)

        let ordered = try QueryStringParserLogic.parse("https://example.com/?b=2&a=1&b=3")
        let prettyExpected = """
        {
          "scheme": "https",
          "username": null,
          "password": null,
          "host": "example.com",
          "port": null,
          "path": "/",
          "fragment": null,
          "query": {
            "b": [
              "2",
              "3"
            ],
            "a": [
              "1"
            ]
          },
          "queryItems": [
            {
              "name": "b",
              "value": "2"
            },
            {
              "name": "a",
              "value": "1"
            },
            {
              "name": "b",
              "value": "3"
            }
          ]
        }
        """
        XCTAssertEqual(QueryStringParserLogic.json(ordered), prettyExpected)
    }

    /// 分隔符后面跟组合字符时，两者是同一个 Character，仍要按分隔符切开。
    func testSeparatorFollowedByCombiningMark() throws {
        let parsed = try QueryStringParserLogic.parse("https://h?q=\u{301}a&\u{301}b=1")
        XCTAssertEqual(parsed.queryItems, [
            QueryStringParserLogic.QueryItem(name: "q", value: "\u{301}a"),
            QueryStringParserLogic.QueryItem(name: "\u{301}b", value: "1"),
        ])
    }

    /// 参数值里有路径或网址的纯查询串，不能当成路径或带协议的 URL。
    func testBareQueryWithPathOrURLValue() throws {
        let path = try QueryStringParserLogic.parse("next=/a/b&x=1")
        XCTAssertEqual(path.path, "")
        XCTAssertEqual(path.queryItems, [
            QueryStringParserLogic.QueryItem(name: "next", value: "/a/b"),
            QueryStringParserLogic.QueryItem(name: "x", value: "1"),
        ])
        let url = try QueryStringParserLogic.parse("url=https://e.com/?x=1")
        XCTAssertNil(url.scheme)
        XCTAssertEqual(url.queryItems, [QueryStringParserLogic.QueryItem(name: "url", value: "https://e.com/?x=1")])
        XCTAssertEqual(try QueryStringParserLogic.parse("/go/https://x").path, "/go/https://x")
    }

    func testAuthorityDelimiters() throws {
        // 用户信息到最后一个 @ 为止，与 WHATWG URL 标准一致。
        let parsed = try QueryStringParserLogic.parse("https://a@b@c/")
        XCTAssertEqual(parsed.username, "a@b")
        XCTAssertEqual(parsed.host, "c")
        XCTAssertThrowsError(try QueryStringParserLogic.parse("https://::1/")) { error in
            XCTAssertEqual(error as? QueryStringParserError, .invalidHost("::1"))
        }
    }

    func testGroupsNamesByBytes() throws {
        let parsed = try QueryStringParserLogic.parse("\u{e9}=1&e\u{301}=2&\u{e9}=3")
        XCTAssertEqual(parsed.groupedQuery.map(\.values), [["1", "3"], ["2"]])
    }

    func testRepeatedNameScales() throws {
        let query = (0..<100_000).map { "a=\($0)" }.joined(separator: "&")
        try assertScales {
            let parsed = try QueryStringParserLogic.parse(query)
            XCTAssertEqual(parsed.groupedQuery.first?.values.count, 100_000)
        }
    }
}
