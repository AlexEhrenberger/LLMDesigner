import AppKit

/// What the play button of a code block does: HTML opens in a browser, Markdown as a finished page in a window of the
/// app, Python runs in a window of the Terminal that stays open.
///
/// Only a click of the person gets here. There is no action for it, so no model and no agent can start code.
enum CodeRunner {
    enum Kind {
        case browser, preview, terminal
    }

    static func kind(of language: CodeLanguage?) -> Kind? {
        switch language {
        case .html: .browser
        case .markdown: .preview
        case .python: .terminal
        case .sql, .css, .javascript, nil: nil
        }
    }

    enum RunError: LocalizedError {
        case noBrowser, noTerminal

        var errorDescription: String? {
            switch self {
            case .noBrowser: "Es wurde kein Browser gefunden. Unter Einstellungen → Code-Blöcke lässt sich einer wählen."
            case .noTerminal: "Das Programm „Terminal“ wurde nicht gefunden."
            }
        }
    }

    // MARK: Running

    @MainActor
    static func run(_ code: String, language: CodeLanguage) {
        Task {
            do {
                switch kind(of: language) {
                case .browser:
                    guard let browser = CodeBrowser.chosen?.url ?? CodeBrowser.standard?.url else { throw RunError.noBrowser }
                    try await open(try page(code, in: newFolder()), with: browser)
                case .preview:
                    CodePreviewWindow.show(code)
                case .terminal:
                    guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { throw RunError.noTerminal }
                    guard confirmsPython() else { return }
                    try await open(try script(code, in: newFolder()), with: terminal)
                case nil:
                    break
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = "Der Code ließ sich nicht starten"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    /// Opens a web project: its files as they are now, in a folder that stays the same for each project, so that a
    /// page already open in the browser shows the new version when it is loaded again.
    @MainActor
    static func run(_ project: [BakeryFile], page: String, id: UUID, pictures: URL) {
        Task {
            do {
                guard let browser = CodeBrowser.chosen?.url ?? CodeBrowser.standard?.url else { throw RunError.noBrowser }
                let file = try await Task.detached { try site(project, page: page, id: id, pictures: pictures) }.value
                try await open(file, with: browser)
            } catch {
                let alert = NSAlert()
                alert.messageText = "Das Projekt ließ sich nicht öffnen"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    @MainActor
    private static func open(_ file: URL, with application: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try await NSWorkspace.shared.open([file], withApplicationAt: application, configuration: configuration)
    }

    /// A model's Python may do everything the person may. The question can be switched off here and in the settings.
    @MainActor
    private static func confirmsPython() -> Bool {
        guard asksBeforePython else { return true }
        let alert = NSAlert()
        alert.messageText = "Python-Code im Terminal ausführen?"
        alert.informativeText = "Der Code läuft mit deinen Rechten: Er kann Dateien lesen, ändern und löschen und ins Internet gehen. Führe nur Code aus, den du gelesen hast."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Ausführen")
        alert.addButton(withTitle: "Abbrechen")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Nicht mehr fragen"
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        if alert.suppressionButton?.state == .on { asksBeforePython = false }
        return true
    }

    private static let askKey = "codePythonFragen"
    static var asksBeforePython: Bool {
        get { AppLibrary.current.settings.object(forKey: askKey) as? Bool ?? true }
        set { AppLibrary.current.settings.set(newValue, forKey: askKey) }
    }

    // MARK: Files

    /// Other programs need files. They are runtime files for one look, not data of the library: they lie in the
    /// temporary folder, readable for this user only, and go after a day, or when a Tresor is locked.
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LLMDesigner-Code", isDirectory: true)

    static func newFolder() throws -> URL {
        let url = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url
    }

    static func clear(olderThan age: TimeInterval = 0, in folder: URL = folder) {
        let files = FileManager.default
        for item in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let changed = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if Date().timeIntervalSince(changed) >= age { try? files.removeItem(at: item) }
        }
    }

    /// The page as a file. The mark at the beginning says UTF-8, so umlauts are right without a `<meta charset>` too.
    static func page(_ code: String, in folder: URL) throws -> URL {
        let file = folder.appendingPathComponent("Vorschau.html")
        try (Data([0xEF, 0xBB, 0xBF]) + Data(code.utf8)).write(to: file)
        return file
    }

    /// A web project as a folder the browser can read. The library itself isn't opened: a page could read the files
    /// around it, and a Tresor must be free to close.
    static func site(_ project: [BakeryFile], page: String, id: UUID, pictures: URL, in folder: URL = folder) throws -> URL {
        let files = FileManager.default
        let root = folder.appendingPathComponent(id.uuidString, isDirectory: true)
        try? files.removeItem(at: root)
        try files.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for file in project {
            let target = root.appendingPathComponent(file.path)
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let text = file.text {
                let mark = file.kind == .html ? Data([0xEF, 0xBB, 0xBF]) : Data()
                try (mark + Data(text.utf8)).write(to: target)
            } else {
                try files.copyItem(at: pictures.appendingPathComponent(file.path), to: target)
            }
        }
        return root.appendingPathComponent(page)
    }

    /// The program and a file that runs it when the Terminal opens it. Behind the program a shell goes on in its
    /// folder: the window stays, whatever the Terminal's settings say about finished programs.
    static func script(_ code: String, in folder: URL) throws -> URL {
        try Data(pythonProgram(code).utf8).write(to: folder.appendingPathComponent("skript.py"))
        let file = folder.appendingPathComponent("Python ausführen.command")
        try Data(launcher.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
    }

    private static let launcher = """
    #!/bin/zsh
    # Ctrl-C ends the program, not this window.
    trap ':' INT
    cd -- "${0:A:h}" || exit 1
    clear
    if command -v python3 >/dev/null; then
        python3 skript.py
        code=$?
        print
        print -- "── Beendet (Code $code). Nochmal: python3 skript.py · Fenster schließen: ⌘W"
    else
        print -- "Python 3 wurde nicht gefunden. Installieren: xcode-select --install"
    fi
    trap - INT
    exec "${SHELL:-/bin/zsh}" -l

    """

    /// The program of a block. A copied session of the interpreter (`>>> x = 1`) holds its output too: only what was
    /// typed is run.
    static func pythonProgram(_ code: String) -> String {
        let lines = code.components(separatedBy: "\n")
        guard lines.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })?.hasPrefix(">>>") == true else { return code + "\n" }
        return lines.compactMap { line -> String? in
            for prompt in [">>> ", "... "] where line.hasPrefix(prompt) { return String(line.dropFirst(prompt.count)) }
            return line == ">>>" || line == "..." ? "" : nil
        }.joined(separator: "\n") + "\n"
    }
}

/// A browser that HTML from code blocks can be shown in.
struct CodeBrowser: Identifiable, Hashable {
    /// The bundle identifier; it stays the same on another Mac, a path may not.
    let id: String
    let name: String
    let url: URL

    private static let key = "codeBrowser"

    /// What the settings say; nil stands for the system's standard browser.
    static var chosenID: String? {
        get { AppLibrary.current.settings.string(forKey: key) }
        set { AppLibrary.current.settings.set(newValue, forKey: key) }
    }

    /// The chosen browser, or nil when none is chosen or it isn't installed here.
    static var chosen: CodeBrowser? {
        chosenID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.flatMap(CodeBrowser.init)
    }

    private static let webAddress = URL(string: "https://example.org")!

    static var standard: CodeBrowser? { NSWorkspace.shared.urlForApplication(toOpen: webAddress).flatMap(CodeBrowser.init) }

    /// The programs that open web addresses and web pages, by name. Some programs take only the addresses.
    static var installed: [CodeBrowser] {
        let pages = Set(NSWorkspace.shared.urlsForApplications(toOpen: .html).compactMap { Bundle(url: $0)?.bundleIdentifier })
        var seen = Set<String>()
        return NSWorkspace.shared.urlsForApplications(toOpen: webAddress).compactMap(CodeBrowser.init)
            .filter { pages.contains($0.id) && seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    init?(_ url: URL) {
        guard let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        self.id = id
        self.url = url
        let name = FileManager.default.displayName(atPath: url.path)
        self.name = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
