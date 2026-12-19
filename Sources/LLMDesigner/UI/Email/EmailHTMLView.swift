import AppKit
import SwiftUI
import WebKit

/// The page a received mail is shown in. Whoever wrote the mail wrote this HTML, so nothing in it may run, load or
/// lead anywhere by itself: scripts are off, a content policy and WebKit's blocking rules stop every address outside,
/// and a click on a link only tells where it would go.
enum EmailHTMLPage {
    /// Tags that can fetch or redirect without being a picture: they get a name the browser doesn't know. Renaming
    /// instead of cutting out needs no guess about where a malformed tag ends.
    private static let outsideTags = try! NSRegularExpression(pattern: #"<(/?)(meta|link|base)(?=[\s/>]|$)"#, options: .caseInsensitive)
    private static let remotePicture = try! NSRegularExpression(
        pattern: #"(\b(src|srcset|background|poster)\s*=\s*["']?\s*(https?:)?//)|(url\(\s*["']?\s*(https?:)?//)"#, options: .caseInsensitive)

    static func wrap(_ html: String, pictures: Bool) -> String {
        let range = NSRange(location: 0, length: (html as NSString).length)
        let tamed = outsideTags.stringByReplacingMatches(in: html, range: range, withTemplate: "<$1x-$2")
        let sources = pictures ? "data: https:" : "data:"
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(sources); style-src 'unsafe-inline'; font-src data:; form-action 'none'; base-uri 'none'">
        <meta name="color-scheme" content="light">
        <style>html{background:#fff;color-scheme:light}body{margin:18px 20px;font:14px/1.5 -apple-system,sans-serif;color:#1c1c1f;overflow-wrap:break-word}img{max-width:100%}blockquote{margin:0 0 0 2px;padding-left:12px;border-left:2px solid #d0d0d6}</style>
        </head><body>
        \(tamed)
        </body></html>
        """
    }

    /// Whether the mail wants pictures from outside. They tell the sender that and when it was opened, so they only
    /// load when the person asks for them.
    static func hasRemotePictures(_ html: String) -> Bool {
        remotePicture.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)) != nil
    }
}

/// Shows `EmailHTMLPage`. Without the blocking rules it shows nothing and says so; the reader falls back to the text.
struct EmailHTMLView: NSViewRepresentable {
    let html: String
    let pictures: Bool
    let onLink: (URL) -> Void
    let onUnavailable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        // A preview on a force click would open the page behind the link.
        view.allowsLinkPreview = false
        view.allowsBackForwardNavigationGestures = false
        // Newsletters are often wider than the column; two fingers make them fit.
        view.allowsMagnification = true
        // Mails are always on white paper; without this the view is dark until the first page is there.
        view.appearance = NSAppearance(named: .aqua)
        view.underPageBackgroundColor = .white
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onLink = onLink
        guard coordinator.html != html || coordinator.pictures != pictures else { return }
        coordinator.html = html
        coordinator.pictures = pictures
        coordinator.load(in: view, unavailable: onUnavailable)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var html: String?
        var pictures = false
        var onLink: (URL) -> Void = { _ in }
        /// Set right before the page is handed over; every other navigation is refused.
        private var expectsPage = false

        func load(in view: WKWebView, unavailable: @escaping () -> Void) {
            guard let html else { return }
            let pictures = pictures
            OfflineWebContent.whenReady(pictures ? .securePictures : .offline) { [weak self, weak view] list in
                // Meanwhile another mail may be on show.
                guard let self, let view, self.html == html, self.pictures == pictures else { return }
                guard let list else { return unavailable() }
                let controller = view.configuration.userContentController
                controller.removeAllContentRuleLists()
                controller.add(list)
                self.expectsPage = true
                view.loadHTMLString(EmailHTMLPage.wrap(html, pictures: pictures), baseURL: nil)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if expectsPage, action.targetFrame?.isMainFrame == true, action.navigationType == .other, action.request.url?.scheme == "about" {
                expectsPage = false
                return decisionHandler(.allow)
            }
            decisionHandler(.cancel)
            guard action.navigationType == .linkActivated, let url = action.request.url, EmailLink.canOpen(url) else { return }
            onLink(url)
        }

        /// Links that ask for a window of their own come through here instead.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, action.navigationType == .linkActivated, EmailLink.canOpen(url) { onLink(url) }
            return nil
        }
    }
}

/// What may be opened from a mail at all: web pages and new mails. No `file:`, no addresses of other programs.
enum EmailLink {
    static func canOpen(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "mailto" || ((scheme == "https" || scheme == "http") && url.host?.isEmpty == false)
    }

    /// Address and subject of a `mailto:` link; its text is left out, because whoever wrote the mail wrote it.
    static func mailto(_ url: URL) -> (to: String, subject: String)? {
        guard url.scheme?.lowercased() == "mailto", let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let subject = parts.queryItems?.first { $0.name.lowercased() == "subject" }?.value ?? ""
        return (MIMEComposer.singleLine(parts.path), MIMEComposer.singleLine(subject))
    }
}

/// Plain text in a mail: to read (links can be clicked) or to write. AppKit's text view, because a mail can be long and
/// an answer has to start above the quote.
struct EmailTextView: NSViewRepresentable {
    @Binding var text: String
    var isEditable = false
    var focusOnAppear = false
    var onLink: (URL) -> Void = { _ in }

    init(text: Binding<String>, focusOnAppear: Bool) {
        _text = text
        isEditable = true
        self.focusOnAppear = focusOnAppear
    }

    init(reading text: String, onLink: @escaping (URL) -> Void) {
        _text = .constant(text)
        self.onLink = onLink
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isEditable = isEditable
        view.isSelectable = true
        view.drawsBackground = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.textContainerInset = NSSize(width: 14, height: 12)
        view.delegate = context.coordinator
        view.setAccessibilityLabel(isEditable ? "Text der Mail" : "Mail")
        show(text, in: view)
        if isEditable, focusOnAppear {
            DispatchQueue.main.async {
                view.window?.makeFirstResponder(view)
                view.setSelectedRange(NSRange(location: 0, length: 0))
            }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        show(text, in: view)
        view.undoManager?.removeAllActions(withTarget: view)
        view.scroll(.zero)
    }

    private func show(_ text: String, in view: NSTextView) {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13.5), .foregroundColor: NSColor(Theme.textPrimary), .paragraphStyle: style]
        let content = NSMutableAttributedString(string: text, attributes: attributes)
        if !isEditable, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            // Newsletters can be endless; their links further down stay text.
            let range = NSRange(location: 0, length: min(content.length, 200_000))
            detector.enumerateMatches(in: text, range: range) { match, _, _ in
                guard let match, let url = match.url, EmailLink.canOpen(url) else { return }
                content.addAttribute(.link, value: url, range: match.range)
            }
        }
        view.textStorage?.setAttributedString(content)
        view.typingAttributes = attributes
        view.insertionPointColor = NSColor(Theme.textPrimary)
        view.linkTextAttributes = [.foregroundColor: NSColor(Theme.accent), .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: EmailTextView
        init(_ parent: EmailTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, parent.isEditable else { return }
            parent.text = view.string
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            if let url = link as? URL { parent.onLink(url) }
            // Handled either way: AppKit must not open it by itself.
            return true
        }
    }
}
