import AppKit
import Testing
@testable import LLMDesigner

/// A real `AppModel` for tests. There is one throwaway library per test run, because the stores read the global
/// `AppLibrary.current` at any time and tests run in parallel. Tests look for what they made, not at whole lists.
@MainActor
enum TestApp {
    private static let library: AppLibrary = {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LLMDesignerTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let library = try! AppLibrary.create(at: folder.appendingPathComponent("Test.llmdlibrary"))
        AppLibrary.current = library
        return library
    }()

    static func model() -> AppModel {
        _ = library
        return shared
    }

    /// One model per run: it loads and starts background work once, as in the app.
    private static let shared: AppModel = {
        let app = AppModel()
        // No test reaches the real Qwen TTS service; those that speak put a stand-in here.
        app.podcastSpeechServer = URL(string: "http://127.0.0.1:9")!
        // No test touches the person's keychain or a real mail server; the mail tests put scripted servers here.
        app.email.credentials = MemoryEmailCredentials()
        app.email.transport = { endpoint in throw MailError.connection(host: endpoint.host, reason: "Im Test gibt es kein Netz.") }
        app.email.tokenFetcher = { _ in throw MailError.connection(host: "login.microsoftonline.com", reason: "Im Test gibt es kein Netz.") }
        app.email.appleMail = AppleMailBridge { _, _ in throw MailError.connection(host: "Apple Mail", reason: "Im Test gibt es kein Apple Mail.") }
        return app
    }()
}

/// Everything that works on the shared model runs one after the other: its settings, endpoint and registry are shared,
/// and main-actor tests would otherwise take turns at every `await`.
@Suite("Actions", .serialized)
enum ActionSuites {}
