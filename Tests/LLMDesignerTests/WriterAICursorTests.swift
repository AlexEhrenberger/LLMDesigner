import AppKit
import Testing
@testable import LLMDesigner

/// The AI cursor stays out of sight until the assistant writes or the person shows it, and typing hides it again.
@MainActor
@Suite("Writer: KI-Cursor")
struct WriterAICursorTests {
    private func editor() -> WriterTextView {
        let textView = WriterTextView.make()
        textView.frame = NSRect(x: 0, y: 0, width: 1000, height: 800)
        textView.load(markdown: "Erster Absatz.\n\nZweiter Absatz.\n", family: .serif, palette: .light)
        return textView
    }

    private func key(_ characters: String, keyCode: UInt16 = 0, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)!
    }

    @Test func hiddenUntilShownOrPlaced() {
        let textView = editor()
        textView.updateAICursorIndicator()
        #expect(textView.aiCursorIndicator.isHidden)
        #expect(!textView.isAICursorShown)

        textView.placeAICursor(at: 5)
        #expect(textView.aiCursorIndicator.isHidden, "Placing it from code (after a proposal) doesn't show it")
        #expect(textView.aiCursorLocation == 5)

        textView.placeAICursor(at: 3, show: true)
        #expect(textView.isAICursorShown)
        #expect(!textView.aiCursorIndicator.isHidden)

        textView.setAICursorShown(false)
        #expect(textView.aiCursorIndicator.isHidden)
        #expect(textView.aiCursorLocation == 3, "Hiding keeps its place")
    }

    @Test func typingHidesItButMovingAroundDoesNot() {
        let textView = editor()
        textView.setAICursorShown(true)
        textView.hideAICursorWhenTyping(key("\u{F702}", keyCode: 123))
        #expect(textView.isAICursorShown, "Arrow keys move, they don't write")
        textView.hideAICursorWhenTyping(key("s", keyCode: 1, modifiers: .command))
        #expect(textView.isAICursorShown, "Shortcuts aren't typing")
        textView.hideAICursorWhenTyping(key("\u{1B}", keyCode: 53))
        #expect(textView.isAICursorShown, "Esc isn't typing")
        textView.hideAICursorWhenTyping(key("a", keyCode: 0))
        #expect(!textView.isAICursorShown)
        #expect(textView.aiCursorIndicator.isHidden)
    }

    @Test func showsWhileTheAssistantWritesAndGoesAtTheEnd() {
        let textView = editor()
        textView.placeAICursor(at: textView.textStorage?.length ?? 0)
        textView.beginAIWriting()
        #expect(!textView.aiCursorIndicator.isHidden, "Visible while the assistant writes")
        // Typing while it writes doesn't hide it: the assistant's text is still coming.
        textView.setAICursorShown(true)
        textView.hideAICursorWhenTyping(key("a"))
        #expect(textView.isAICursorShown)
        textView.updateAIWriting("Neuer Text")
        textView.finishAIWriting("Neuer Text")
        #expect(!textView.isAIWriting)
        #expect(!textView.isAICursorShown)
        #expect(textView.aiCursorIndicator.isHidden, "Gone again once the text is in")
        #expect(textView.textStorage?.string.contains("Neuer Text") == true)
    }

    @Test func stateTellsTheBarWhetherItShows() {
        let textView = editor()
        #expect(!textView.state.isAICursorShown)
        textView.setAICursorShown(true)
        #expect(textView.state.isAICursorShown)
    }
}
