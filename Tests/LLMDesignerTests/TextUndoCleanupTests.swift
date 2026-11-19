import Testing
import AppKit
@testable import LLMDesigner

extension ActionSuites {
/// All text views of a window share its undo manager, and their typing steps don't keep the view alive. A view that
/// leaves the window, or whose text is replaced from outside, has to take its steps off the stack, or ⌘Z messages
/// freed memory (the crash of 2026-11-19) or applies ranges that no longer fit.
@MainActor
@Suite("Rückgängig: Textfelder räumen ab", .serialized)
struct TextUndoCleanupTests {
    /// A window that is never shown, for its undo manager.
    private func window() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        return window
    }

    /// Puts the view in the window and types into it as one undo step.
    private func type(_ text: String, into view: NSTextView, in window: NSWindow) throws -> UndoManager {
        if view.window == nil {
            view.frame = NSRect(x: 0, y: 0, width: 300, height: 40)
            window.contentView?.addSubview(view)
        }
        window.makeFirstResponder(view)
        let undo = try #require(view.undoManager)
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        view.insertText(text, replacementRange: view.selectedRange())
        undo.endUndoGrouping()
        #expect(undo.canUndo, "Das Tippen ist ein Schritt, den ⌘Z zurücknehmen kann")
        return undo
    }

    private func storyView() -> StoryTextView {
        let view = StoryTextView(frame: .zero)
        view.allowsUndo = true
        view.dataDisplay.view = view
        return view
    }

    private func noteLineView() -> NoteLineTextView {
        let view = NoteLineTextView(frame: .zero)
        view.allowsUndo = true
        view.dataDisplay.view = view
        return view
    }

    private func codeView() -> CodeEditorTextView {
        let view = CodeEditorTextView(frame: .zero)
        view.isRichText = false
        view.allowsUndo = true
        return view
    }

    // MARK: Leaving the window (a page changed, a to-do removed)

    @Test func storyFieldLeavingTheWindowTakesItsTypingAlong() throws {
        let window = window()
        defer { window.close() }
        let undo = try type("Figur", into: storyView(), in: window)
        defer { undo.removeAllActions() }
        window.contentView?.subviews.forEach { $0.removeFromSuperview() }
        #expect(!undo.canUndo)
    }

    @Test func noteLineLeavingTheWindowTakesItsTypingAlong() throws {
        let window = window()
        defer { window.close() }
        let undo = try type("Einkauf", into: noteLineView(), in: window)
        defer { undo.removeAllActions() }
        window.contentView?.subviews.forEach { $0.removeFromSuperview() }
        #expect(!undo.canUndo)
    }

    @Test func codeViewLeavingTheWindowTakesItsTypingAlong() throws {
        let window = window()
        defer { window.close() }
        let undo = try type("\\section{Eins}", into: codeView(), in: window)
        defer { undo.removeAllActions() }
        window.contentView?.subviews.forEach { $0.removeFromSuperview() }
        #expect(!undo.canUndo)
    }

    /// What else the window can take back (a to-do deleted, a slide moved) stays when a text field goes.
    @Test func otherStepsOfTheWindowStay() throws {
        let window = window()
        defer { window.close() }
        let undo = try type("Einkauf", into: noteLineView(), in: window)
        defer { undo.removeAllActions() }
        var undone = false
        undo.beginUndoGrouping()
        undo.registerUndo(withTarget: window) { _ in undone = true }
        undo.endUndoGrouping()
        window.contentView?.subviews.forEach { $0.removeFromSuperview() }
        #expect(undo.canUndo)
        undo.undo()
        #expect(undone)
        #expect(!undo.canUndo)
    }

    // MARK: Text put in from outside (another field, the power access, another note)

    @Test func storyFieldTextFromOutsideDropsOldTyping() throws {
        let window = window()
        defer { window.close() }
        let view = storyView()
        let undo = try type("Figur", into: view, in: window)
        defer { undo.removeAllActions() }
        view.dataDisplay.set("Ganz anderer Text")
        #expect(view.string == "Ganz anderer Text")
        #expect(!undo.canUndo)
    }

    @Test func noteLineTextFromOutsideDropsOldTyping() throws {
        let window = window()
        defer { window.close() }
        let view = noteLineView()
        let undo = try type("Einkauf", into: view, in: window)
        defer { undo.removeAllActions() }
        view.dataDisplay.set("Brot")
        #expect(view.string == "Brot")
        #expect(!undo.canUndo)
    }

    /// The same text again (the binding after typing) leaves the typing undoable.
    @Test func sameTextFromOutsideKeepsTyping() throws {
        let window = window()
        defer { window.close() }
        let view = noteLineView()
        let undo = try type("Einkauf", into: view, in: window)
        defer { undo.removeAllActions() }
        view.dataDisplay.set("Einkauf")
        #expect(undo.canUndo)
    }

    /// A line with a data field shows its values once left: ⌘Z must not apply the typed ranges to that text.
    @Test func leavingALineWithDataFieldsDropsItsTyping() throws {
        let window = window()
        defer { window.close() }
        let view = noteLineView()
        let undo = try type("Gruß {{nix.da}}", into: view, in: window)
        defer { undo.removeAllActions() }
        window.makeFirstResponder(nil)
        #expect(view.dataDisplay.raw == "Gruß {{nix.da}}", "Die Zeile zeigt jetzt die Werte")
        #expect(!undo.canUndo)
    }

    @Test func codeViewTextFromOutsideDropsOldTyping() throws {
        let window = window()
        defer { window.close() }
        let view = codeView()
        let undo = try type("# Titel", into: view, in: window)
        defer { undo.removeAllActions() }
        view.replaceText(with: "# Neu geladen")
        #expect(view.string == "# Neu geladen")
        #expect(!undo.canUndo)
    }
}
}
