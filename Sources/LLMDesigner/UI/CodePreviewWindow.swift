import AppKit
import SwiftUI

/// Markdown from a code block as the page it makes, in a window of its own. Every click opens another window, so two
/// versions can stand side by side.
@MainActor
final class CodePreviewWindow: NSObject, NSWindowDelegate {
    /// The open windows; nothing else holds them.
    private static var open: [CodePreviewWindow] = []
    private let window: NSWindow

    @discardableResult
    static func show(_ markdown: String) -> NSWindow {
        let preview = CodePreviewWindow(markdown)
        // Each window a step further, so none hides the one before.
        if let last = open.last?.window {
            preview.window.setFrameTopLeftPoint(NSPoint(x: last.frame.minX + 24, y: last.frame.maxY - 24))
        } else {
            preview.window.center()
        }
        open.append(preview)
        preview.window.makeKeyAndOrderFront(nil)
        return preview.window
    }

    /// When the library closes, its content goes from the screen.
    static func closeAll() {
        open.forEach { $0.window.close() }
    }

    private init(_ markdown: String) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        window.title = Self.title(of: markdown)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.minSize = NSSize(width: 360, height: 240)
        window.contentView = NSHostingView(rootView: CodePreview(markdown: markdown).tint(Theme.accent))
        window.setContentSize(NSSize(width: 760, height: 720))
        window.delegate = self
    }

    /// The first heading names the window.
    static func title(of markdown: String) -> String {
        for block in MarkdownParser.parse(markdown) {
            if case .heading(_, let text) = block { return "Vorschau: " + String(InlineMarkdown.render(text).characters.prefix(60)) }
        }
        return "Markdown-Vorschau"
    }

    func windowWillClose(_ notification: Notification) {
        Self.open.removeAll { $0 === self }
    }
}

private struct CodePreview: View {
    let markdown: String

    var body: some View {
        ScrollView {
            MarkdownView(text: markdown)
                .frame(maxWidth: 760)
                .padding(.horizontal, 32)
                .padding(.vertical, 28)
                .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
    }
}
