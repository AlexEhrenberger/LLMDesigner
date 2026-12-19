import SwiftUI

/// Lets the buttons of the studio work on the text of the open file, so ⌘Z takes it back.
@MainActor
final class BakeryEditorController {
    fileprivate(set) weak var textView: BakeryTextView?

    /// Lays out the code; false when it already was, or can't be read.
    @discardableResult
    func format() -> Bool { textView?.formatCode() ?? false }

    func insert(_ text: String) {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
        textView.insertText(text, replacementRange: textView.selectedRange())
    }
}

/// The text of one file: colours and indentation for its language, line numbers, no "smart" typing. What is typed
/// goes to the library at once, which writes it back.
struct BakeryEditor: NSViewRepresentable {
    let text: String
    let language: CodeLanguage?
    let controller: BakeryEditorController
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = BakeryTextView.scrollableTextView()
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(Theme.background)
        scrollView.borderType = .noBorder
        guard let textView = scrollView.documentView as? BakeryTextView else { return scrollView }
        textView.language = language
        textView.isRichText = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.font = BakeryTextView.codeFont
        textView.textColor = NSColor(Theme.textPrimary)
        textView.backgroundColor = NSColor(Theme.background)
        textView.insertionPointColor = NSColor(Theme.accent)
        textView.textContainerInset = NSSize(width: 6, height: 12)
        textView.string = text
        textView.delegate = context.coordinator
        textView.setAccessibilityLabel("Code")
        let ruler = LineNumberRuler(textView: textView, scrollView: scrollView)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        controller.textView = textView
        textView.highlight()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? BakeryTextView else { return }
        controller.textView = textView
        // The model, a formatter or another program wrote the file; while a letter is being composed, it waits.
        guard textView.string != text, !textView.hasMarkedText() else { return }
        let selection = textView.selectedRange()
        let place = scrollView.contentView.bounds.origin
        textView.replaceText(with: text)
        textView.setSelectedRange(NSRange(location: min(selection.location, (text as NSString).length), length: 0))
        textView.highlight()
        scrollView.contentView.scroll(to: place)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        scrollView.verticalRulerView?.needsDisplay = true
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: BakeryEditor
        private var highlightPending = false

        init(_ parent: BakeryEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? BakeryTextView else { return }
            parent.onChange(textView.string)
            textView.enclosingScrollView?.verticalRulerView?.needsDisplay = true
            guard !highlightPending else { return }
            highlightPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self, weak textView] in
                self?.highlightPending = false
                textView?.highlight()
            }
        }
    }
}

final class BakeryTextView: CodeEditorTextView {
    static let codeFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    var language: CodeLanguage?
    private var unit: String { language?.indent ?? "  " }

    /// Colours as temporary attributes: the text itself stays plain.
    func highlight() {
        guard let layoutManager else { return }
        let whole = NSRange(location: 0, length: (string as NSString).length)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: whole)
        guard let language, whole.length <= 300_000 else { return }
        for token in CodeHighlighter.tokens(in: string, language: language) {
            guard let colour = CodeTheme.dynamicColor(token.kind) else { continue }
            layoutManager.addTemporaryAttribute(.foregroundColor, value: colour, forCharacterRange: token.range)
        }
    }

    @discardableResult
    func formatCode() -> Bool {
        guard let language else { return false }
        let code = string
        let formatted = CodeFormatter.format(code, language: language)
        guard formatted != code else { return false }
        // The caret stays on its line.
        let line = (code as NSString).substring(to: selectedRange().location).filter { $0 == "\n" }.count
        let lines = formatted.components(separatedBy: "\n")
        let at = min(line, lines.count - 1)
        guard replace(NSRange(location: 0, length: (code as NSString).length), with: formatted) else { return false }
        undoManager?.setActionName("Formatieren")
        setSelectedRange(NSRange(location: lines[..<at].reduce(0) { $0 + $1.utf16.count + 1 } + lines[at].utf16.count, length: 0))
        scrollRangeToVisible(selectedRange())
        highlight()
        return true
    }

    private func replace(_ range: NSRange, with text: String) -> Bool {
        guard shouldChangeText(in: range, replacementString: text) else { return false }
        textStorage?.replaceCharacters(in: range, with: NSAttributedString(string: text, attributes: typingAttributes))
        didChangeText()
        return true
    }

    // MARK: Typing

    private func lineStart(at location: Int) -> Int {
        (string as NSString).lineRange(for: NSRange(location: location, length: 0)).location
    }

    override func insertNewline(_ sender: Any?) {
        let text = string as NSString
        let selection = selectedRange()
        let start = lineStart(at: selection.location)
        let line = text.substring(with: NSRange(location: start, length: selection.location - start))
        let indent = CodeIndentation.nextIndent(after: line, language: language)
        let leading = String(line.prefix { $0 == " " || $0 == "\t" })
        let next = NSMaxRange(selection) < text.length ? text.substring(with: NSRange(location: NSMaxRange(selection), length: 1)) : ""
        // Between brackets the closing one goes to a line of its own.
        let isBetween = indent.count > leading.count && (["}", ")", "]"].contains(next) || (language == .html && text.substring(from: NSMaxRange(selection)).hasPrefix("</")))
        insertText("\n" + indent + (isBetween ? "\n" + leading : ""), replacementRange: selection)
        if isBetween { setSelectedRange(NSRange(location: selectedRange().location - (leading as NSString).length - 1, length: 0)) }
    }

    /// A closing bracket at the start of a line moves back to where its block began.
    override func insertText(_ string: Any, replacementRange: NSRange) {
        let selection = selectedRange()
        if let typed = string as? String, typed == "}", selection.length == 0, language != .html {
            let start = lineStart(at: selection.location)
            let before = (self.string as NSString).substring(with: NSRange(location: start, length: selection.location - start))
            if before.hasSuffix(unit), before.allSatisfy({ $0 == " " }) {
                super.insertText(typed, replacementRange: NSRange(location: selection.location - unit.utf16.count, length: unit.utf16.count))
                return
            }
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func insertTab(_ sender: Any?) {
        if selectedRange().length > 0 { shiftLines(by: 1) } else { insertText(unit, replacementRange: selectedRange()) }
    }

    override func insertBacktab(_ sender: Any?) { shiftLines(by: -1) }

    private func shiftLines(by levels: Int) {
        let text = string as NSString
        var range = text.lineRange(for: selectedRange())
        // The break behind the last line isn't part of what moves.
        if range.length > 0, text.character(at: NSMaxRange(range) - 1) == 0x0A { range.length -= 1 }
        let lines = text.substring(with: range).components(separatedBy: "\n")
        let moved = lines.map { $0.isEmpty ? $0 : CodeIndentation.shifted($0, by: levels, unit: unit) }.joined(separator: "\n")
        let hadSelection = selectedRange().length > 0
        let caret = selectedRange().location
        guard moved != text.substring(with: range), replace(range, with: moved) else { return }
        let length = (moved as NSString).length
        setSelectedRange(hadSelection ? NSRange(location: range.location, length: length) : NSRange(location: max(range.location, caret + length - range.length), length: 0))
        highlight()
    }
}

/// The numbers of the lines, left of the code. A line that wraps has one number.
private final class LineNumberRuler: NSRulerView {
    private weak var textView: BakeryTextView?
    private var observers: [NSObjectProtocol] = []

    init(textView: BakeryTextView, scrollView: NSScrollView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 42
        // Without it the ruler draws over the text since macOS 14.
        clipsToBounds = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        textView.postsFrameChangedNotifications = true
        for (name, object) in [(NSView.boundsDidChangeNotification, scrollView.contentView as NSView), (NSView.frameDidChangeNotification, textView)] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.needsDisplay = true }
            })
        }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(Theme.background).setFill()
        bounds.fill()
        drawHashMarksAndLabels(in: dirtyRect)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let layoutManager = textView.layoutManager, let container = textView.textContainer, let scrollView else { return }
        let text = textView.string as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular), .foregroundColor: NSColor(Theme.textTertiary)]
        let top = textView.textContainerOrigin.y - scrollView.contentView.bounds.origin.y
        func label(_ number: Int, at y: CGFloat, height: CGFloat) {
            let label = "\(number)" as NSString
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: y + (height - size.height) / 2), withAttributes: attributes)
        }
        let visible = scrollView.contentView.bounds.offsetBy(dx: 0, dy: -textView.textContainerOrigin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: container)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var number = 1
        text.enumerateSubstrings(in: NSRange(location: 0, length: min(characters.location, text.length)), options: [.byLines, .substringNotRequired]) { _, _, enclosing, _ in
            if NSMaxRange(enclosing) <= characters.location { number += 1 }
        }
        var location = text.lineRange(for: NSRange(location: min(characters.location, text.length), length: 0)).location
        while location < text.length, location <= NSMaxRange(characters) {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            let glyph = layoutManager.glyphIndexForCharacter(at: location)
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            label(number, at: top + fragment.minY, height: fragment.height)
            number += 1
            location = NSMaxRange(line)
        }
        // The empty line behind the last break, or an empty file.
        if location >= text.length, text.length == 0 || text.character(at: text.length - 1) == 0x0A {
            let extra = layoutManager.extraLineFragmentRect
            label(number, at: top + extra.minY, height: extra.height > 0 ? extra.height : 16)
        }
    }
}
