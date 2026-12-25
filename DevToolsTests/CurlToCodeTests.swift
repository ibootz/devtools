import XCTest
@testable import DevTools

final class CurlToCodeTests: XCTestCase {

    func testParseBasicGet() throws {
        let request = try CurlToCodeLogic.parse("curl https://example.com/api/items")

        XCTAssertEqual(request.method, "GET")
        XCTAssertEqual(request.url, "https://example.com/api/items")
        XCTAssertTrue(request.headers.isEmpty)
        XCTAssertNil(request.body)
        XCTAssertTrue(request.formFields.isEmpty)
        XCTAssertNil(request.username)
        XCTAssertNil(request.password)
        XCTAssertFalse(request.followRedirects)
        XCTAssertFalse(request.compressed)
        XCTAssertFalse(request.insecure)
    }

    func testParsePostJSONWithLineContinuation() throws {
        let command = """
        curl -X POST 'https://api.example.com/items' \\
          -H 'Content-Type: application/json' \\
          -H 'X-Trace: abc' \\
          -d '{"name":"demo"}'
        """
        let request = try CurlToCodeLogic.parse(command)

        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url, "https://api.example.com/items")
        XCTAssertEqual(request.headers, [
            CurlHeader(name: "Content-Type", value: "application/json"),
            CurlHeader(name: "X-Trace", value: "abc"),
        ])
        XCTAssertEqual(request.body, #"{"name":"demo"}"#)
        XCTAssertTrue(request.formFields.isEmpty)
    }

    func testParseDataOptionsAndUrlEncode() throws {
        let command = "curl -d 'a=1' --data-raw 'b=2' --data-urlencode 'msg=hello world' https://httpbin.org/post"
        let request = try CurlToCodeLogic.parse(command)

        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.body, "a=1&b=2&msg=hello%20world")
        XCTAssertEqual(request.headers, [
            CurlHeader(name: "Content-Type", value: "application/x-www-form-urlencoded"),
        ])

        XCTAssertEqual(CurlToCodeLogic.encodeDataURLEncode("q=a b&c"), "q=a%20b%26c")
        XCTAssertEqual(CurlToCodeLogic.encodeDataURLEncode("plain text"), "plain%20text")
        XCTAssertEqual(CurlToCodeLogic.percentEncode("a b/c"), "a%20b%2Fc")
    }

    func testParseFormAuthAndFlags() throws {
        let command = "curl -F 'file=@/tmp/a.png' -F 'name=demo' --form-string 'raw=@not-a-file' -u 'alice:secret' -L -k https://upload.example.com/files"
        let request = try CurlToCodeLogic.parse(command)

        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url, "https://upload.example.com/files")
        XCTAssertNil(request.body)
        XCTAssertEqual(request.formFields, [
            CurlFormField(name: "file", value: "/tmp/a.png", isFile: true),
            CurlFormField(name: "name", value: "demo", isFile: false),
            CurlFormField(name: "raw", value: "@not-a-file", isFile: false),
        ])
        XCTAssertEqual(request.username, "alice")
        XCTAssertEqual(request.password, "secret")
        XCTAssertTrue(request.followRedirects)
        XCTAssertTrue(request.insecure)
        XCTAssertFalse(request.compressed)
        XCTAssertTrue(request.headers.isEmpty)

        let noPassword = try CurlToCodeLogic.parse("curl -u bob https://example.com")
        XCTAssertEqual(noPassword.username, "bob")
        XCTAssertEqual(noPassword.password, "")
    }

    func testParseHeadAndCompressedDefaults() throws {
        let command = "curl -I --compressed -A 'MyAgent/1.0' -b 'sid=42' -e 'https://ref.example.com' -H 'X-Empty' https://example.com/ping"
        let request = try CurlToCodeLogic.parse(command)

        XCTAssertEqual(request.method, "HEAD")
        XCTAssertTrue(request.headers.contains(CurlHeader(name: "User-Agent", value: "MyAgent/1.0")))
        XCTAssertTrue(request.headers.contains(CurlHeader(name: "Cookie", value: "sid=42")))
        XCTAssertTrue(request.headers.contains(CurlHeader(name: "Referer", value: "https://ref.example.com")))
        XCTAssertTrue(request.headers.contains(CurlHeader(name: "Accept-Encoding", value: "gzip, deflate")))
        XCTAssertFalse(request.headers.contains { $0.name == "X-Empty" })
        XCTAssertTrue(request.compressed)
        XCTAssertNil(request.body)
    }

    func testJSONFlagAndGetQuery() throws {
        let json = try CurlToCodeLogic.parse(#"curl --json '{"a":1}' https://api.example.com/events"#)
        XCTAssertEqual(json.method, "POST")
        XCTAssertEqual(json.body, #"{"a":1}"#)
        XCTAssertTrue(json.headers.contains(CurlHeader(name: "Content-Type", value: "application/json")))
        XCTAssertTrue(json.headers.contains(CurlHeader(name: "Accept", value: "application/json")))

        let get = try CurlToCodeLogic.parse("curl -G -d q=swift -d page=2 https://api.example.com/search?lang=en")
        XCTAssertEqual(get.method, "GET")
        XCTAssertEqual(get.url, "https://api.example.com/search?lang=en&q=swift&page=2")
        XCTAssertNil(get.body)
        XCTAssertTrue(get.headers.isEmpty)
    }

    func testShortOptionForms() throws {
        let attached = try CurlToCodeLogic.parse("curl -XPUT -H'Accept: text/plain' -d'x=1' https://example.com/res")
        XCTAssertEqual(attached.method, "PUT")
        XCTAssertEqual(attached.headers, [
            CurlHeader(name: "Accept", value: "text/plain"),
            CurlHeader(name: "Content-Type", value: "application/x-www-form-urlencoded"),
        ])
        XCTAssertEqual(attached.body, "x=1")
        XCTAssertEqual(attached.url, "https://example.com/res")

        let combined = try CurlToCodeLogic.parse("curl -sSL https://example.com")
        XCTAssertEqual(combined.method, "GET")
        XCTAssertTrue(combined.followRedirects)

        let inline = try CurlToCodeLogic.parse("curl --request=DELETE --header='X-A: 1' https://example.com/x")
        XCTAssertEqual(inline.method, "DELETE")
        XCTAssertEqual(inline.headers, [CurlHeader(name: "X-A", value: "1")])
    }

    func testTokenizeQuoting() throws {
        let input = #"curl -H "X-Test: \"quoted\"" -d $'line1\nline2' 'https://example.com/a b'"#
        let tokens = try CurlToCodeLogic.tokenize(input)
        XCTAssertEqual(tokens, [
            "curl",
            "-H",
            #"X-Test: "quoted""#,
            "-d",
            "line1\nline2",
            "https://example.com/a b",
        ])

        let continued = try CurlToCodeLogic.tokenize("curl \\\n  https://example.com")
        XCTAssertEqual(continued, ["curl", "https://example.com"])

        let empty = try CurlToCodeLogic.tokenize(#"curl """#)
        XCTAssertEqual(empty, ["curl", ""])
    }

    func testGenerateSwift() throws {
        let output = try CurlToCodeLogic.convert("curl https://api.example.com/items", to: .swift)
        let expected = #"""
        import Foundation

        var request = URLRequest(url: URL(string: "https://api.example.com/items")!)
        request.httpMethod = "GET"

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                print("Error: \(error)")
                return
            }
            if let data = data {
                print(String(data: data, encoding: .utf8) ?? "")
            }
        }
        task.resume()
        """#
        XCTAssertEqual(output, expected)
    }

    func testGeneratePython() throws {
        let command = #"curl -X POST https://api.example.com/items -H 'Content-Type: application/json' -d '{"name":"demo"}'"#
        let output = try CurlToCodeLogic.convert(command, to: .python)
        let expected = #"""
        import requests

        url = "https://api.example.com/items"
        headers = {
            "Content-Type": "application/json",
        }
        data = "{\"name\":\"demo\"}"

        response = requests.post(url, headers=headers, data=data)
        print(response.text)
        """#
        XCTAssertEqual(output, expected)
    }

    func testGenerateJavaScript() throws {
        let command = #"curl -X POST https://api.example.com/items -H 'Content-Type: application/json' -d '{"name":"demo"}'"#
        let output = try CurlToCodeLogic.convert(command, to: .javascript)
        let expected = #"""
        const response = await fetch("https://api.example.com/items", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
          },
          body: "{\"name\":\"demo\"}",
        });
        const text = await response.text();
        console.log(text);
        """#
        XCTAssertEqual(output, expected)
    }

    func testGenerateGo() throws {
        let command = #"curl -X POST https://api.example.com/items -H 'Content-Type: application/json' -d '{"name":"demo"}'"#
        let output = try CurlToCodeLogic.convert(command, to: .go)
        let expected = #"""
        package main

        import (
        	"fmt"
        	"io"
        	"net/http"
        	"strings"
        )

        func main() {
        	payload := strings.NewReader("{\"name\":\"demo\"}")

        	req, err := http.NewRequest("POST", "https://api.example.com/items", payload)
        	if err != nil {
        		panic(err)
        	}
        	req.Header.Add("Content-Type", "application/json")

        	res, err := http.DefaultClient.Do(req)
        	if err != nil {
        		panic(err)
        	}
        	defer res.Body.Close()

        	body, err := io.ReadAll(res.Body)
        	if err != nil {
        		panic(err)
        	}
        	fmt.Println(string(body))
        }
        """#
        XCTAssertEqual(output, expected)
    }

    func testGenerateMultipartForm() throws {
        let command = "curl -F 'file=@/tmp/a.png' -F 'name=demo' https://upload.example.com/files"

        let swift = try CurlToCodeLogic.convert(command, to: .swift)
        XCTAssertTrue(swift.contains(#"let boundary = "Boundary-\(UUID().uuidString)""#))
        XCTAssertTrue(swift.contains(#"appendBody("Content-Disposition: form-data; name=\"file\"; filename=\"/tmp/a.png\"\r\n\r\n")"#))
        XCTAssertTrue(swift.contains(#"request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")"#))
        XCTAssertTrue(swift.contains("request.httpBody = body"))

        let python = try CurlToCodeLogic.convert(command, to: .python)
        XCTAssertTrue(python.contains(#""file": open("/tmp/a.png", "rb"),"#))
        XCTAssertTrue(python.contains(#""name": "demo","#))
        XCTAssertTrue(python.contains("response = requests.post(url, data=data, files=files)"))

        let js = try CurlToCodeLogic.convert(command, to: .javascript)
        XCTAssertTrue(js.contains("formData.append(\"file\", fileInput.files[0]); // file: /tmp/a.png"))
        XCTAssertTrue(js.contains("formData.append(\"name\", \"demo\");"))
        XCTAssertTrue(js.contains("  body: formData,"))

        let go = try CurlToCodeLogic.convert(command, to: .go)
        XCTAssertTrue(go.contains("\"mime/multipart\""))
        XCTAssertTrue(go.contains(#"writer.WriteField("name", "demo")"#))
        XCTAssertTrue(go.contains(#"req, err := http.NewRequest("POST", "https://upload.example.com/files", &buf)"#))
        XCTAssertTrue(go.contains(#"req.Header.Set("Content-Type", writer.FormDataContentType())"#))
    }

    func testGenerateAuthAndInsecure() throws {
        let output = try CurlToCodeLogic.convert("curl -u alice:secret -k -L https://example.com/secure", to: .swift)
        let token = Data("alice:secret".utf8).base64EncodedString()
        XCTAssertTrue(output.contains("request.setValue(\"Basic \(token)\", forHTTPHeaderField: \"Authorization\")"))
        XCTAssertTrue(output.contains("// Note: -k/--insecure was used"))

        let python = try CurlToCodeLogic.convert("curl -u alice:secret -k -L https://example.com/secure", to: .python)
        XCTAssertTrue(python.contains(#"response = requests.get(url, auth=("alice", "secret"), verify=False)"#))

        let js = try CurlToCodeLogic.convert("curl -u alice:secret -k -L https://example.com/secure", to: .javascript)
        XCTAssertTrue(js.contains(#""Authorization": "Basic " + btoa("alice:secret"),"#))
        XCTAssertTrue(js.contains("// Note: -k/--insecure is not supported by fetch"))

        let go = try CurlToCodeLogic.convert("curl -u alice:secret -k -L https://example.com/secure", to: .go)
        XCTAssertTrue(go.contains(#"req.SetBasicAuth("alice", "secret")"#))
        XCTAssertTrue(go.contains("InsecureSkipVerify: true"))
        XCTAssertTrue(go.contains(#"res, err := client.Do(req)"#))
        XCTAssertTrue(go.contains("\"crypto/tls\""))
    }

    func testParseErrors() {
        assertParseError("   ", equals: .emptyInput)
        assertParseError("wget https://example.com", equals: .invalidCommand("wget"))
        assertParseError("curl", equals: .missingURL)
        assertParseError("curl -X POST", equals: .missingURL)
        assertParseError("curl -H", equals: .missingOptionValue("-H"))
        assertParseError("curl 'https://example.com", equals: .unterminatedQuote)
        assertParseError("curl example.com", equals: .invalidURL("example.com"))
        assertParseError("curl ftp://example.com/file", equals: .invalidURL("ftp://example.com/file"))
    }

    func testControlCharacterEscapesPerLanguage() throws {
        let command = "curl https://example.com -d 'a\u{01}b'"
        XCTAssertTrue(try CurlToCodeLogic.convert(command, to: .swift).contains(#"Data("a\u{0001}b".utf8)"#))
        for language in [CurlTargetLanguage.python, .javascript, .go] {
            XCTAssertTrue(try CurlToCodeLogic.convert(command, to: language).contains(#""a\u0001b""#), "\(language)")
        }
    }

    func testDoubleQuotedLiteralEscapes() {
        XCTAssertEqual(CurlToCodeLogic.doubleQuotedLiteral("a\"b\\c\nd\te"), #""a\"b\\c\nd\te""#)
        XCTAssertEqual(CurlToCodeLogic.doubleQuotedLiteral("\u{01}"), #""\u0001""#)
        XCTAssertEqual(CurlToCodeLogic.swiftLiteral("a\"b\\c\nd\te\u{01}"), #""a\"b\\c\nd\te\u{0001}""#)
    }

    private func assertParseError(_ input: String, equals expected: CurlParseError, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try CurlToCodeLogic.parse(input), file: file, line: line) { error in
            XCTAssertEqual(error as? CurlParseError, expected, file: file, line: line)
        }
    }
}
