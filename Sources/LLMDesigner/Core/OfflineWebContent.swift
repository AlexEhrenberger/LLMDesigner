import WebKit

/// The app's web views show its own pages: diagrams and slide designs, sometimes from a design file or a document of
/// someone else. Such a page must not fetch anything: an image address could carry data out, or tell a server that the
/// document was opened. So network addresses are blocked for every page.
@MainActor
enum OfflineWebContent {
    /// Which addresses a page may reach.
    enum Reach: String {
        /// None.
        case offline
        /// Pictures over https, nothing else: a mail whose pictures the person asked for.
        case securePictures
    }

    static func rules(_ reach: Reach) -> String {
        guard reach == .securePictures else { return rulesJSON }
        let pictures = #"{"trigger": {"url-filter": "^https://", "resource-type": ["image"]}, "action": {"type": "ignore-previous-rules"}}"#
        return rulesJSON.trimmingCharacters(in: .whitespacesAndNewlines).dropLast() + ", " + pictures + "]"
    }

    static let rulesJSON = """
    [
      {"trigger": {"url-filter": "^https?://"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "^wss?://"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "^ftp://"}, "action": {"type": "block"}}
    ]
    """

    private static var lists: [Reach: WKContentRuleList] = [:]
    /// Who waits for rules that are being compiled; an entry, even an empty one, means they are.
    private static var waiting: [Reach: [(WKContentRuleList?) -> Void]] = [:]

    /// Calls back with the compiled rules, compiling them once. The store is a temporary folder: the rules are made
    /// from this text in a moment, and nothing of the app belongs in `~/Library/WebKit`.
    static func whenReady(_ reach: Reach = .offline, _ body: @escaping (WKContentRuleList?) -> Void) {
        if let list = lists[reach] { return body(list) }
        guard waiting[reach] == nil else {
            waiting[reach]?.append(body)
            return
        }
        waiting[reach] = [body]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LLMDesigner-WebRules", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let store = WKContentRuleListStore(url: folder) else { return finish(reach, nil) }
        store.compileContentRuleList(forIdentifier: reach.rawValue, encodedContentRuleList: rules(reach)) { compiled, error in
            if let error { print("LLMDesigner: Web-Regeln: \(error.localizedDescription)") }
            MainActor.assumeIsolated { finish(reach, compiled) }
        }
    }

    private static func finish(_ reach: Reach, _ compiled: WKContentRuleList?) {
        lists[reach] = compiled
        let callbacks = waiting.removeValue(forKey: reach) ?? []
        callbacks.forEach { $0(compiled) }
    }
}

extension WKWebView {
    /// Loads a page with network addresses blocked. Without the rules nothing is shown: a missing diagram is better
    /// than a page that can reach out.
    /// `blocked` hears when the page isn't loaded for want of the rules, so a caller waiting for it can go on.
    func loadOfflineHTML(_ html: String, blocked: (() -> Void)? = nil) {
        OfflineWebContent.whenReady { [weak self] list in
            guard let self else { return }
            guard let list else { blocked?(); return }
            self.configuration.userContentController.remove(list)
            self.configuration.userContentController.add(list)
            self.loadHTMLString(html, baseURL: nil)
        }
    }
}

extension SlideDesign {
    /// A design file without external addresses: `url(https://…)` and `@import`. The web view blocks them anyway; this
    /// keeps a page from waiting for something that never comes.
    static func removingExternalResources(_ css: String) -> String {
        var result = css.replacingOccurrences(of: #"(?i)@import\s+[^;]*(https?:|//)[^;]*;"#, with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: #"(?i)url\(\s*['"]?\s*(https?:|wss?:|ftp:|//)[^)]*\)"#, with: "none", options: .regularExpression)
        return result
    }
}
