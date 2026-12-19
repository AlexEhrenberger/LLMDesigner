import AppKit
import SwiftUI

/// Lets content run under the transparent title bar and makes the window clear for its glass background.
/// No NSToolbar on purpose: with one, AppKit swallows clicks on SwiftUI controls in the
/// title bar area that appear after launch (e.g. the top bar buttons once the sidebar is hidden).
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ConfiguringView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ConfiguringView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.titlebarSeparatorStyle = .none
            // Clear, so the glass (`WindowGlass`) shows the desktop behind the window.
            window.isOpaque = false
            window.backgroundColor = .clear
            MainWindow.window = window
        }
    }
}

/// The main window, for what has to be shown in or beside it.
@MainActor
enum MainWindow {
    static weak var window: NSWindow?
}
