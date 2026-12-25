import AppKit
import SwiftUI
import XCTest
@testable import DevTools

/// 把每个工具真实渲染到窗口里，像用户一样键入内容，再从界面上读出结果。
///
/// 覆盖视图与逻辑之间的接线：选项传错、没有触发重算、渲染崩溃都会在这里暴露。
/// 设置环境变量 `DT_SHOTS=<目录>` 时额外输出浅色与深色截图，供人工检查外观。
/// 按分类拆成多个测试类，Xcode 才能把它们分到不同进程并行。
@MainActor
class ToolRenderingTestCase: XCTestCase {

    /// 依次键入到各输入框的内容，以及界面上应出现的结果片段。
    ///
    /// 单行输入框记为 `line`，多行文本区记为 `text`，都按界面顺序。
    private struct Sample {
        var line: [String] = []
        var text: [String] = []
        let expected: String
    }

    private static let samples: [Tool.ID: Sample] = [
        "unixtime": Sample(line: ["0"], expected: "1970-01-01T00:00:00Z"),
        "jsonformatter": Sample(text: [#"{"b":[1,2],"a":"中"}"#], expected: "  \"b\": ["),
        "base64encode": Sample(text: ["你好"], expected: "5L2g5aW9"),
        // 载荷为 {"sub":"1234567890","name":"John Doe","iat":1516239022}，jwt.io 的公开示例。
        "jwt": Sample(
            line: ["your-256-bit-secret"],
            text: ["eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"],
            expected: "\"name\" : \"John Doe\""
        ),
        "regextester": Sample(line: [#"(\d+)-(\d+)"#], text: ["tel 10-86 and 20-88"], expected: "20-88"),
        "urlencode": Sample(text: ["a b"], expected: "a%20b"),
        "querystringparser": Sample(text: ["https://example.com/p?a=1&b=2"], expected: #""host": "example.com""#),
        "htmlencode": Sample(text: ["<b>"], expected: "&lt;b&gt;"),
        "backslash": Sample(text: ["a\tb"], expected: #"a\tb"#),
        "yaml2json": Sample(text: ["a: 1"], expected: "\"a\": 1"),
        "json2yaml": Sample(text: [#"{"a": [1]}"#], expected: "a:"),
        "numberbase": Sample(line: ["255"], expected: "11111111"),
        "htmlformatter": Sample(text: ["<div><p>x</p></div>"], expected: "\n  <p>"),
        "cssformatter": Sample(text: ["a{color:red}"], expected: "  color: red"),
        "jsformatter": Sample(text: ["function f(){return 1}"], expected: "  return 1"),
        "erbformatter": Sample(text: ["<div><%= x %></div>"], expected: "<%= x %>"),
        "lessformatter": Sample(text: [".a{.b{color:red}}"], expected: "    color: red"),
        "scssformatter": Sample(text: [".a{&:hover{color:red}}"], expected: "  &:hover {"),
        "xmlformatter": Sample(text: ["<a><b>1</b></a>"], expected: "\n  <b>"),
        "sqlformatter": Sample(text: ["select a from t where b=1"], expected: "\n"),
        "json2csv": Sample(text: [#"[{"n":"A","v":1}]"#], expected: "n,v"),
        "csv2json": Sample(text: ["n,v\nA,1"], expected: "\"n\": \"A\""),
        "html2jsx": Sample(text: [#"<div class="a">x</div>"#], expected: #"className="a""#),
        "php2json": Sample(text: ["['a' => 1]"], expected: "\"a\": 1"),
        "json2php": Sample(text: [#"{"a":1}"#], expected: "'a' => 1"),
        "phpserializer": Sample(text: [#"{"a":1}"#], expected: #"a:1:{s:1:"a";i:1;}"#),
        "phpunserializer": Sample(text: [#"a:1:{s:1:"a";i:1;}"#], expected: "\"a\": 1"),
        "svg2css": Sample(text: [#"<svg xmlns="http://www.w3.org/2000/svg"/>"#], expected: "background-image"),
        "curl2code": Sample(text: ["curl https://example.com"], expected: "https://example.com"),
        "quicktype": Sample(text: [#"{"id":1}"#], expected: "interface Root"),
        "hex2ascii": Sample(text: ["48 69"], expected: "Hi"),
        "ascii2hex": Sample(text: ["Hi"], expected: "48 69"),
        "linesortdedupe": Sample(text: ["b\na"], expected: "a\nb"),
        "certdecoder": Sample(text: ["bad"], expected: "证书"),
        "hashing": Sample(text: ["abc"], expected: "900150983cd24fb0d6963f7d28e17f72"),
        "stringcaseconverter": Sample(text: ["hello world"], expected: "helloWorld"),
        "stringinspect": Sample(text: ["abc"], expected: "YWJj"),
        "textdiff": Sample(text: ["a\nb\n", "a\nc\n"], expected: "a\nb\nc\n"),
        "colortools": Sample(line: ["#ff0000"], expected: "rgb(255, 0, 0)"),
        "cronparser": Sample(line: ["0 9 * * 1-5"], expected: "MON, TUE, WED, THU, FRI"),
        "markdownpreview": Sample(text: ["# Hi"], expected: "预览"),
        "htmlpreview": Sample(text: ["<h1>Hi</h1>"], expected: "预览"),
        "qrcode": Sample(text: ["https://example.com"], expected: "512 × 512"),
        // 打开即有内容，或需要图片输入。
        "loremipsum": Sample(expected: "Lorem ipsum"),
        "randomstringgenerator": Sample(expected: "字符池 62 个字符"),
        "uuidtool": Sample(expected: "36 字符"),
        "base64image": Sample(expected: "拖入图片"),
    ]

    fileprivate func check(_ category: ToolCategory) throws {
        let shots = ProcessInfo.processInfo.environment["DT_SHOTS"].map { URL(fileURLWithPath: $0) }
        for tool in ToolRegistry.shared.tools where tool.category == category {
            let window = Self.window(for: tool)
            defer { window.close() }
            let content = try XCTUnwrap(window.contentView)
            Self.settle(content)

            let sample = try XCTUnwrap(Self.samples[tool.id], "\(tool.id)：新增工具请补一条界面样例")
            Self.type(sample, into: content, of: window, tool: tool.id)
            XCTAssertTrue(
                Self.wait(for: sample.expected, in: content),
                "\(tool.id)：界面上没有出现「\(sample.expected)」，实际为 \(Self.outputs(in: content))"
            )
            if let shots {
                for appearance in Self.appearances {
                    try Self.capture(window, named: tool.id, in: appearance, into: shots)
                }
            }
        }
    }

    // MARK: - 驱动界面

    private static func window(for tool: Tool) -> NSWindow {
        // 平时没有辅助功能客户端，SwiftUI 不会生成无障碍节点。
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 940, height: 700),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ToolView(tool: tool).background(Theme.pageFill))
        window.orderBack(nil)
        return window
    }

    fileprivate static func settle(_ view: NSView, for seconds: TimeInterval = 0.03) {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func type(_ sample: Sample, into root: NSView, of window: NSWindow, tool: Tool.ID) {
        func insert(_ text: String, into editor: NSTextView) {
            editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
            settle(root)
        }
        for (index, text) in sample.line.enumerated() {
            let fields = descendants(of: root).compactMap { $0 as? NSTextField }.filter(\.isEditable)
            guard fields.indices.contains(index), window.makeFirstResponder(fields[index]),
                  let editor = fields[index].currentEditor() as? NSTextView else {
                XCTFail("\(tool)：找不到第 \(index + 1) 个单行输入框")
                return
            }
            insert(text, into: editor)
        }
        for (index, text) in sample.text.enumerated() {
            let editors = descendants(of: root).compactMap { $0 as? PlaceholderTextView }.filter(\.isEditable)
            guard editors.indices.contains(index), window.makeFirstResponder(editors[index]) else {
                XCTFail("\(tool)：找不到第 \(index + 1) 个文本区")
                return
            }
            insert(text, into: editors[index])
        }
    }

    private static func wait(for expected: String, in root: NSView) -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            settle(root)
            if outputs(in: root).contains(where: { $0.contains(expected) }) { return true }
        }
        return false
    }

    /// 只读文本区的内容，加上 SwiftUI 文字（经辅助功能树读取）。
    private static func outputs(in root: NSView) -> [String] {
        let areas = descendants(of: root).compactMap { ($0 as? PlaceholderTextView).flatMap { $0.isEditable ? nil : $0.string } }
        return areas + labels(of: root, depth: 0)
    }

    /// SwiftUI 的无障碍节点不声明 `NSAccessibilityProtocol`，只能按方法名取值。
    private static func labels(of element: Any, depth: Int) -> [String] {
        guard depth < 40, let element = element as? NSObject, !(element is NSTextView) else { return [] }
        func value(_ name: String) -> Any? {
            let selector = NSSelectorFromString(name)
            return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() : nil
        }
        let own = ["accessibilityValue", "accessibilityLabel"].compactMap { value($0) as? String }
        let children = value("accessibilityChildren") as? [Any] ?? []
        return own + children.flatMap { labels(of: $0, depth: depth + 1) }
    }

    fileprivate static func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    /// 由窗口服务器合成的画面，含标题栏、侧栏材质与网页内容；`cacheDisplay` 画不出这些。
    ///
    /// 新版 SDK 不再对 Swift 开放这个函数，截自己进程的窗口也不需要录屏权限，故按符号名取用。
    private static func snapshot(of window: NSWindow) -> CGImage? {
        typealias Create = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let includingWindow: UInt32 = 1 << 3
        let ignoringFraming: UInt32 = 1 << 0
        return unsafeBitCast(symbol, to: Create.self)(.null, includingWindow, UInt32(window.windowNumber), ignoringFraming)?
            .takeRetainedValue()
    }

    fileprivate static let appearances = [(suffix: "light", name: NSAppearance.Name.aqua), (suffix: "dark", name: .darkAqua)]

    fileprivate static func capture(
        _ window: NSWindow,
        named name: String,
        in appearance: (suffix: String, name: NSAppearance.Name),
        into folder: URL
    ) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        window.appearance = NSAppearance(named: appearance.name)
        settle(try XCTUnwrap(window.contentView), for: 0.4) // 等网页预览与外观切换完成
        let image = NSBitmapImageRep(cgImage: try XCTUnwrap(snapshot(of: window)))
        try image.representation(using: .png, properties: [:])?
            .write(to: folder.appendingPathComponent("\(name)-\(appearance.suffix).png"))
    }
}

final class InspectorRenderingTests: ToolRenderingTestCase {
    func testEveryToolRespondsToTyping() throws { try check(.inspector) }
}

final class FormatterRenderingTests: ToolRenderingTestCase {
    func testEveryToolRespondsToTyping() throws { try check(.formatter) }
}

final class EncoderRenderingTests: ToolRenderingTestCase {
    func testEveryToolRespondsToTyping() throws { try check(.encoder) }
}

final class ConverterRenderingTests: ToolRenderingTestCase {
    func testEveryToolRespondsToTyping() throws { try check(.converter) }
}

final class GeneratorRenderingTests: ToolRenderingTestCase {
    func testEveryToolRespondsToTyping() throws { try check(.generator) }
}

/// 整个窗口：侧栏、标题栏与工具区。
final class ShellRenderingTests: ToolRenderingTestCase {
    private let suite = "ShellRenderingTests"

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func open(_ library: ToolLibrary, size: NSSize) throws -> (NSWindow, NSView) {
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView(library: library))
        window.orderBack(nil)
        let content = try XCTUnwrap(window.contentView)
        Self.settle(content, for: 0.3)
        return (window, content)
    }

    func testSwitchingToolsKeepsTheirInput() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let library = ToolLibrary(defaults: defaults)
        library.selection = "urlencode"
        let (window, content) = try open(library, size: NSSize(width: 1180, height: 780))
        defer { window.close() }

        func editors() -> [PlaceholderTextView] {
            Self.descendants(of: content).compactMap { $0 as? PlaceholderTextView }
        }
        let input = try XCTUnwrap(editors().first(where: \.isEditable))
        input.insertText("a b", replacementRange: NSRange(location: 0, length: 0))
        Self.settle(content, for: 0.1)
        library.selection = "jsonformatter"
        Self.settle(content, for: 0.2)
        XCTAssertFalse(input.isEditable, "隐藏的工具不应再接受输入")
        library.selection = "urlencode"
        Self.settle(content, for: 0.2)
        XCTAssertTrue(input.isEditable)
        XCTAssertEqual(input.string, "a b")
        XCTAssertTrue(editors().contains { $0.string == "a%20b" })
    }

    func testCaptureWholeWindow() throws {
        guard let folder = ProcessInfo.processInfo.environment["DT_SHOTS"] else { throw XCTSkip("只在需要截图时运行") }
        let library = ToolLibrary(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        library.selection = "textdiff"
        library.toggleFavorite("jwt")
        library.toggleFavorite("jsonformatter")
        // 工具栏材质不随窗口外观即时切换，须在开窗前就定好外观。
        defer { NSApp.appearance = nil }
        for appearance in Self.appearances {
            NSApp.appearance = NSAppearance(named: appearance.name)
            for (name, size) in [("shell", NSSize(width: 1180, height: 780)), ("shell-small", NSSize(width: 860, height: 560))] {
                let (window, _) = try open(library, size: size)
                defer { window.close() }
                try Self.capture(window, named: name, in: appearance, into: URL(fileURLWithPath: folder))
            }
        }
    }
}
