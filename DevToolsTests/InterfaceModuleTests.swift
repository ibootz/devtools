import AppKit
import SwiftUI
import XCTest
@testable import DevTools

@MainActor
final class ToolLibraryTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "ToolLibraryTests"

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    func testRestoresSelectionFavoritesAndCollapsedSections() {
        let library = ToolLibrary(defaults: defaults)
        XCTAssertEqual(library.selection, ToolRegistry.shared.tools.first?.id)
        library.selection = "jwt"
        library.toggleFavorite("hashing")
        library.toggleFavorite("jwt")
        library.setExpanded("编码", false)

        let restored = ToolLibrary(defaults: defaults)
        XCTAssertEqual(restored.selection, "jwt")
        XCTAssertEqual(restored.favorites, ["hashing", "jwt"])
        XCTAssertFalse(restored.isExpanded("编码"))
        XCTAssertTrue(restored.isExpanded("检查"))
    }

    func testDropsUnknownToolIDs() {
        defaults.set("removed-tool", forKey: "library.selection")
        defaults.set(["removed-tool", "jwt"], forKey: "library.favorites")
        let library = ToolLibrary(defaults: defaults)
        XCTAssertEqual(library.selection, ToolRegistry.shared.tools.first?.id)
        XCTAssertEqual(library.favorites, ["jwt"])
    }

    func testKeepsOnlyRecentToolsAlive() {
        let library = ToolLibrary(defaults: defaults)
        let ids = ToolRegistry.shared.tools.prefix(8).map(\.id)
        ids.forEach { library.selection = $0 }
        XCTAssertEqual(library.alive, Array(ids.reversed().prefix(ToolLibrary.aliveLimit)))
        library.selection = ids[5]
        XCTAssertEqual(library.alive.first, ids[5])
        XCTAssertEqual(Set(library.alive).count, ToolLibrary.aliveLimit)
    }
}

final class TextMetricsTests: XCTestCase {
    func testLineStartsHandleEveryLineEnding() {
        XCTAssertEqual(TextMetrics.lineStarts(of: ""), [0])
        XCTAssertEqual(TextMetrics.lineStarts(of: "a\nb"), [0, 2])
        XCTAssertEqual(TextMetrics.lineStarts(of: "a\r\nb\rc\n"), [0, 3, 5, 7])
        XCTAssertEqual(TextMetrics.lineStarts(of: "😀\n中"), [0, 3])
    }

    func testLineCountMatchesLineStarts() {
        for text in ["", "a", "a\n", "a\r\nb", "\r\r\n\n", "中\n😀\r\n"] {
            XCTAssertEqual(TextMetrics.lineCount(of: text), TextMetrics.lineStarts(of: text).count, "\(text.debugDescription)")
        }
    }

    func testSummary() {
        XCTAssertNil(TextMetrics.summary(of: ""))
        XCTAssertEqual(TextMetrics.summary(of: "中😀\nb"), "4 字符 · 2 行")
    }
}

@MainActor
final class BackgroundValueTests: XCTestCase {
    func testSmallInputIsComputedImmediately() {
        let value = BackgroundValue(0, syncLimit: 10)
        value.update(size: 10) { 7 }
        XCTAssertEqual(value.value, 7)
        XCTAssertFalse(value.isUpdating)
    }

    func testLargeInputKeepsOldValueUntilDone() async throws {
        let value = BackgroundValue(0, syncLimit: 10, debounce: .milliseconds(5))
        value.update(size: 11) { 7 }
        XCTAssertEqual(value.value, 0)
        XCTAssertTrue(value.isUpdating)
        try await waitUntilIdle(value)
        XCTAssertEqual(value.value, 7)
    }

    func testStaleResultNeverOverwritesNewerOne() async throws {
        let value = BackgroundValue(0, syncLimit: 10, debounce: .zero)
        value.update(size: 11) { Thread.sleep(forTimeInterval: 0.1); return 1 }
        try await Task.sleep(for: .milliseconds(30)) // 让第一次计算真正开始
        value.update(size: 5) { 2 }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(value.value, 2)
        XCTAssertFalse(value.isUpdating)
    }

    private func waitUntilIdle(_ value: BackgroundValue<Int>) async throws {
        for _ in 0..<200 where value.isUpdating { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(value.isUpdating)
    }
}

@MainActor
final class CodeTextViewTests: XCTestCase {
    private func host(_ view: CodeTextView) -> (NSWindow, CodeTextContainer) {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 600, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderBack(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        func find(_ view: NSView) -> CodeTextContainer? {
            (view as? CodeTextContainer) ?? view.subviews.lazy.compactMap(find).first
        }
        return (window, find(window.contentView!)!)
    }

    /// 直引号被替换成弯引号会让 JSON 无法解析。
    func testDisablesAutomaticSubstitutions() {
        let (window, container) = host(CodeTextView(text: .constant("")))
        defer { window.close() }
        let view = container.textView
        XCTAssertFalse(view.isAutomaticQuoteSubstitutionEnabled)
        XCTAssertFalse(view.isAutomaticDashSubstitutionEnabled)
        XCTAssertFalse(view.isAutomaticTextReplacementEnabled)
        XCTAssertFalse(view.isAutomaticSpellingCorrectionEnabled)
    }

    func testReplacingContentCanBeUndone() {
        let (window, container) = host(CodeTextView(text: .constant("旧内容")))
        defer { window.close() }
        container.setText("新内容", undoable: true)
        XCTAssertEqual(container.textView.string, "新内容")
        container.textView.undoManager?.undo()
        XCTAssertEqual(container.textView.string, "旧内容")
    }

    /// 防止大文本退回到一次性排版全文：5 MB 多行与 1 MB 单行都应很快显示。
    func testLargeTextIsDisplayedQuickly() {
        let (window, container) = host(CodeTextView(text: .constant(""), isEditable: false))
        defer { window.close() }
        let lines = String(repeating: "{\"id\": 12345, \"name\": \"some value here\"},\n", count: 120_000)
        let single = String(repeating: "{\"id\":12345,\"name\":\"value\"},", count: 36_000)
        for (name, text, limit) in [("5 MB 多行", lines, 2.0), ("1 MB 单行", single, 2.0)] {
            let start = Date()
            container.setText(text, undoable: false)
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let elapsed = Date().timeIntervalSince(start)
            print("显示耗时 \(name)：\(Int(elapsed * 1000)) ms")
            XCTAssertLessThan(elapsed, limit, name)
        }
    }
}
