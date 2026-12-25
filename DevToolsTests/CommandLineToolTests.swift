import XCTest
@testable import DevTools

@MainActor
final class CommandLineToolTests: XCTestCase {

    private func run(_ arguments: String..., input: String? = nil) -> (output: String, error: String, status: Int32) {
        let result = CommandLineTool.run(arguments) { input.map { Data($0.utf8) } }
        return (String(decoding: result.output, as: UTF8.self), result.error, result.status)
    }

    /// 每个命令各跑一次，确认接到了对应的逻辑。
    func testEveryCommandProducesItsResult() {
        let samples: [String: (input: String, expected: String)] = [
            "html": ("<div><p>x</p></div>", "<div>\n  <p>x</p>\n</div>\n"),
            "css": ("a{b:c}", "a {\n  b: c;\n}\n"),
            "scss": ("a{b:c}", "a {\n  b: c;\n}\n"),
            "less": ("a{b:c}", "a {\n  b: c;\n}\n"),
            "js": ("function f(){return 1}", "function f() {\n  return 1\n}\n"),
            "erb": ("<p><%= a %></p>", "<p><%= a %></p>\n"),
            "xml": ("<a><b>1</b></a>", "<a>\n  <b>1</b>\n</a>\n"),
            "sql": ("select a from t", "SELECT\n  a\nFROM\n  t\n"),
            "html2jsx": ("<p class=\"a\">x</p>", "<p className=\"a\">x</p>\n"),
            "svg2css": ("<svg/>", "background-image: url("),
            "json2php": ("[1]", "[\n    1\n]\n"),
            "php2json": ("['a' => 1]", "{\n  \"a\": 1\n}\n"),
            "php-serialize": ("{\"a\":1}", "a:1:{s:1:\"a\";i:1;}\n"),
            "php-unserialize": ("a:1:{s:1:\"a\";i:1;}", "{\n  \"a\": 1\n}\n"),
            "json2csv": ("[{\"a\":1,\"b\":2}]", "a,b\n1,2\n"),
            "csv2json": ("a\n1", "\"a\": \"1\""),
            "json2yaml": ("{\"a\":1}", "a: 1\n"),
            "yaml2json": ("a: 1", "{\n  \"a\": 1\n}\n"),
            "json2code": ("{\"a\":1}", "export interface Root"),
            "curl2code": ("curl https://example.com", "import Foundation"),
            "jwt": ("eyJhbGciOiJIUzI1NiJ9.eyJleHAiOjF9.x", "\"expired\": true"),
            "cron": ("* * * * *", ":00 "),
        ]
        XCTAssertEqual(Set(samples.keys).union(["qrcode"]), Set(CommandLineTool.commands.map(\.name)))
        for (name, sample) in samples {
            let result = run(name, input: sample.input)
            XCTAssertEqual(result.status, 0, "\(name)：\(result.error)")
            XCTAssertTrue(result.output.contains(sample.expected), "\(name)：\(result.output)")
        }
    }

    func testOptions() {
        XCTAssertEqual(run("js", "--minify", "--text", "a = 1;  b").output, "a=1;b\n")
        XCTAssertEqual(run("css", "--indent", "tab", "--text", "a{b:c}").output, "a {\n\tb: c;\n}\n")
        XCTAssertEqual(run("json2csv", "--delimiter", "tab", "--text", "[{\"a\":1,\"b\":2}]").output, "a\tb\n1\t2\n")
        XCTAssertTrue(run("csv2json", "--infer-types", "--text", "a\n1").output.contains("\"a\": 1"))
        XCTAssertTrue(run("json2code", "--lang", "swift", "--name", "User", "--text", "{\"a\":1}").output.contains("struct User"))
        XCTAssertTrue(run("curl2code", "--lang", "python", "--text", "curl https://example.com").output.contains("import requests"))
        XCTAssertEqual(run("cron", "--count", "3", "--text", "0 0 * * *").output.split(separator: "\n").count, 3)
    }

    func testReadsFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sql")
        try Data("select 1".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(run("sql", file.path, "--minify").output, "select 1\n")
    }

    func testQRCodeWritesReadableImage() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(run("qrcode", "--output", file.path, input: "你好\n").output, file.path + "\n")
        XCTAssertEqual(QRCodeLogic.read(from: try XCTUnwrap(NSImage(contentsOf: file))), ["你好"])
    }

    /// 内容有误返回 1，用法有误返回 2；两者都不向标准输出写东西。
    func testFailures() {
        for (result, status) in [
            (run("js", input: "f("), Int32(1)),
            (run("json2yaml", input: ""), 1),
            (run("nope"), 2),
            (run("sql"), 2),
            (run("sql", "/不存在.sql"), 2),
            (run("sql", "--lang", "go", input: "select 1"), 2),
            (run("sql", "--indent", input: "select 1"), 2),
            (run("sql", "--indent", "3", input: "select 1"), 2),
            (run("sql", "--minify", "--indent", "3", input: "select 1"), 2),
            (run("json2code", "--lang", "rust", input: "{}"), 2),
            (run("cron", "--count", "0", input: "* * * * *"), 2),
            (run("qrcode", input: "a"), 2),
        ] {
            XCTAssertEqual(result.status, status, result.error)
            XCTAssertEqual(result.output, "")
            XCTAssertFalse(result.error.isEmpty)
        }
        XCTAssertEqual(CommandLineTool.run(["sql"]) { Data([0xFF]) }.status, 1)
    }

    func testHelpListsEveryCommand() {
        let help = run().output
        XCTAssertEqual(run("--help").output, help)
        for command in CommandLineTool.commands {
            XCTAssertTrue(help.contains("  \(command.name) "), command.name)
            XCTAssertEqual(run(command.name, "--help").output, command.usage + "\n")
        }
    }
}
