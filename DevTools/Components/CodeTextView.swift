import SwiftUI
import AppKit

/// 文本中的一段着色，范围按 UTF-16 计。
struct TextHighlight: Equatable {
    var range: NSRange
    var background: NSColor
    var foreground: NSColor?
}

/// 等宽文本区：行号、占位文案、撤销、查找条、拖入文件读取内容。
///
/// 用 AppKit 实现而不是 `TextEditor` / `Text`：后两者会一次性排版全文，几百 KB 就明显卡顿，
/// 且 `TextEditor` 会把直引号替换成弯引号，破坏 JSON 与代码。
struct CodeTextView: NSViewRepresentable {
    @Binding var text: String
    var placeholder = ""
    var isEditable = true
    var highlights: [TextHighlight] = []

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> CodeTextContainer {
        let container = CodeTextContainer()
        container.textView.delegate = context.coordinator
        return container
    }

    func updateNSView(_ container: CodeTextContainer, context: Context) {
        context.coordinator.text = $text
        let isEnabled = context.environment.isEnabled
        container.textView.isEditable = isEditable && isEnabled
        container.textView.isSelectable = isEnabled
        if !isEnabled { container.resignFocus() }
        container.textView.placeholder = placeholder
        if context.coordinator.current != text {
            context.coordinator.current = text
            // 打开工具时填入的初始内容不进撤销栈，否则 ⌘Z 会把它清空。
            container.setText(text, undoable: isEditable && context.coordinator.isLoaded)
        }
        context.coordinator.isLoaded = true
        container.setHighlights(highlights)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        /// 最近一次与视图同步的内容；避免每次刷新都从 NSTextView 取全文比较。
        var current = ""
        var isLoaded = false
        /// 每个文本区独立撤销；共用窗口的撤销栈会改到别的工具里。
        private let undoManager = UndoManager()

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            // 桥接来的字符串每次遍历都要跨 Objective-C，先转成原生存储。
            var value = view.string
            value.makeContiguousUTF8()
            guard value != current else { return }
            current = value
            text.wrappedValue = value
        }

        func undoManager(for view: NSTextView) -> UndoManager? { undoManager }
    }
}

/// 行号栏 + 可滚动文本视图。
final class CodeTextContainer: NSView {
    let textView: PlaceholderTextView
    private let scrollView = NSScrollView()
    private let gutter: LineNumberGutter
    private var highlights: [TextHighlight] = []

    init() {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        // 只排版可见部分，大文本才能即时显示。
        layoutManager.allowsNonContiguousLayout = true
        let textContainer = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)
        storage.addLayoutManager(layoutManager)
        textView = PlaceholderTextView(frame: .zero, textContainer: textContainer)
        gutter = LineNumberGutter(textView: textView)
        super.init(frame: .zero)

        textView.configureForCode()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        gutter.scrollView = scrollView
        addSubview(scrollView)
        addSubview(gutter)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(viewportChanged),
                           name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        center.addObserver(self, selector: #selector(contentChanged),
                           name: NSText.didChangeNotification, object: textView)
        contentChanged()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) 未使用") }

    override var isFlipped: Bool { true }

    /// 整体替换内容；`undoable` 时记入撤销栈，粘贴与清空因此可以 ⌘Z 还原。
    func setText(_ text: String, undoable: Bool) {
        let new = NSAttributedString(string: text, attributes: PlaceholderTextView.codeAttributes)
        let full = NSRange(location: 0, length: textView.textStorage?.length ?? 0)
        if undoable {
            guard textView.shouldChangeText(in: full, replacementString: text) else { return }
            textView.textStorage?.replaceCharacters(in: full, with: new)
            textView.didChangeText()
        } else {
            textView.textStorage?.setAttributedString(new)
            contentChanged()
        }
        textView.scroll(.zero)
        highlights = []
    }

    func resignFocus() {
        if let window, window.firstResponder === textView { window.makeFirstResponder(nil) }
    }

    func setHighlights(_ new: [TextHighlight]) {
        guard new != highlights, let layoutManager = textView.layoutManager else { return }
        highlights = new
        let length = (textView.string as NSString).length
        let full = NSRange(location: 0, length: length)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: full)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
        for item in new where NSMaxRange(item.range) <= length {
            layoutManager.addTemporaryAttribute(.backgroundColor, value: item.background, forCharacterRange: item.range)
            if let foreground = item.foreground {
                layoutManager.addTemporaryAttribute(.foregroundColor, value: foreground, forCharacterRange: item.range)
            }
        }
    }

    override func layout() {
        super.layout()
        let gutterWidth = gutter.preferredWidth
        gutter.frame = NSRect(x: 0, y: 0, width: gutterWidth, height: bounds.height)
        scrollView.frame = NSRect(x: gutterWidth, y: 0, width: max(0, bounds.width - gutterWidth), height: bounds.height)
        // 点击文本下方的空白处也应获得焦点。
        textView.minSize = NSSize(width: 0, height: scrollView.contentSize.height)
        gutter.needsDisplay = true
    }

    @objc private func viewportChanged() { gutter.needsDisplay = true }

    @objc private func contentChanged() {
        gutter.reindex()
        needsLayout = true
        gutter.needsDisplay = true
        if textView.string.isEmpty { textView.needsDisplay = true }
    }
}

final class PlaceholderTextView: NSTextView {
    static let codeFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    static let codeAttributes: [NSAttributedString.Key: Any] = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 2
        return [.font: codeFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
    }()
    /// 拖入文件的读取上限，避免误拖大文件把界面拖死。
    private static let maxDroppedFileSize = 20 * 1024 * 1024

    var placeholder = "" {
        didSet { if placeholder != oldValue { needsDisplay = true } }
    }

    func configureForCode() {
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        smartInsertDeleteEnabled = false
        drawsBackground = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainerInset = NSSize(width: 4, height: 8)
        font = Self.codeFont
        defaultParagraphStyle = Self.codeAttributes[.paragraphStyle] as? NSParagraphStyle
        typingAttributes = Self.codeAttributes
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        var attributes = Self.codeAttributes
        attributes[.foregroundColor] = NSColor.placeholderTextColor
        let padding = textContainer?.lineFragmentPadding ?? 0
        let origin = NSPoint(x: textContainerOrigin.x + padding, y: textContainerOrigin.y)
        let size = NSSize(width: max(0, bounds.width - 2 * origin.x), height: bounds.height)
        (placeholder as NSString).draw(in: NSRect(origin: origin, size: size), withAttributes: attributes)
    }

    // MARK: - 拖入文件

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard isEditable, let content = Self.droppedText(from: sender.draggingPasteboard) else {
            return super.performDragOperation(sender)
        }
        let full = NSRange(location: 0, length: (string as NSString).length)
        guard shouldChangeText(in: full, replacementString: content) else { return false }
        replaceCharacters(in: full, with: content)
        didChangeText()
        return true
    }

    private static func droppedText(from pasteboard: NSPasteboard) -> String? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let url = pasteboard.readObjects(forClasses: [NSURL.self], options: options)?.first as? URL,
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxDroppedFileSize
        else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}

/// 行号栏：只画可见行。
final class LineNumberGutter: NSView {
    private weak var textView: NSTextView?
    weak var scrollView: NSScrollView?
    /// 每个逻辑行起点的 UTF-16 偏移。
    private var lineStarts: [Int] = [0]
    private let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular),
        .foregroundColor: NSColor.tertiaryLabelColor
    ]

    init(textView: NSTextView) {
        self.textView = textView
        super.init(frame: .zero)
        clipsToBounds = true
        setAccessibilityHidden(true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) 未使用") }

    override var isFlipped: Bool { true }

    var preferredWidth: CGFloat {
        CGFloat(max(2, String(lineStarts.count).count)) * 7 + 16
    }

    func reindex() {
        lineStarts = TextMetrics.lineStarts(of: textView?.string ?? "")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let textView, let scrollView, let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }
        let visible = scrollView.contentView.bounds
        let inset = textView.textContainerOrigin.y
        let length = (textView.string as NSString).length

        func draw(line index: Int, at rect: NSRect) {
            let label = String(index + 1) as NSString
            let size = label.size(withAttributes: attributes)
            let y = rect.minY + inset - visible.minY + (PlaceholderTextView.codeFont.pointSize * 1.2 - size.height) / 2
            label.draw(at: NSPoint(x: bounds.width - size.width - 8, y: y), withAttributes: attributes)
        }

        let glyphs = layoutManager.glyphRange(forBoundingRect: visible.offsetBy(dx: 0, dy: -inset), in: container)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var index = firstLine(startingAtOrAfter: characters.location)
        while index < lineStarts.count, lineStarts[index] < min(length, NSMaxRange(characters)) {
            let glyph = layoutManager.glyphIndexForCharacter(at: lineStarts[index])
            draw(line: index, at: layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil))
            index += 1
        }
        // 末尾空行没有字形，由布局管理器单独给出位置。
        if index == lineStarts.count - 1, lineStarts[index] == length {
            draw(line: index, at: length == 0 ? .zero : layoutManager.extraLineFragmentRect)
        }
    }

    private func firstLine(startingAtOrAfter offset: Int) -> Int {
        var low = 0
        var high = lineStarts.count
        while low < high {
            let middle = (low + high) / 2
            if lineStarts[middle] < offset { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
