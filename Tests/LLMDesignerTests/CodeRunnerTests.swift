import AppKit
import Testing
@testable import LLMDesigner

@Suite("Code-Blöcke ausführen")
struct CodeRunnerTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("llmd-code-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func everyLanguageHasItsPlace() {
        #expect(CodeRunner.kind(of: .html) == .browser)
        #expect(CodeRunner.kind(of: .markdown) == .preview)
        #expect(CodeRunner.kind(of: .python) == .terminal)
        #expect(CodeRunner.kind(of: .sql) == nil)
        #expect(CodeRunner.kind(of: nil) == nil)
    }

    @Test func thePageIsMarkedAsUTF8() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = try Data(contentsOf: CodeRunner.page("<p>Äpfel</p>", in: folder))
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        #expect(String(decoding: data.dropFirst(3), as: UTF8.self) == "<p>Äpfel</p>")
    }

    /// The launcher as the Terminal starts it, with a stand-in for the shell that keeps the window open.
    @Test(arguments: [("print('Grüße', 6 * 7)", "Grüße 42", "Code 0"), ("import sys\nsys.exit(3)", "", "Code 3"), ("x = ", "SyntaxError", "Code 1")])
    func pythonRunsAndAShellGoesOn(code: String, output: String, status: String) throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let shell = folder.appendingPathComponent("shell")
        try "#!/bin/sh\necho SHELL GEHT WEITER in $(pwd)\n".write(to: shell, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shell.path)
        let script = try CodeRunner.script(code, in: folder)

        let process = Process(), pipe = Pipe()
        process.executableURL = script
        process.environment = ["PATH": "/usr/bin:/bin", "SHELL": shell.path, "TERM": "xterm", "LANG": "de_DE.UTF-8"]
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(output.isEmpty || text.contains(output))
        #expect(text.contains(status))
        #expect(text.contains("SHELL GEHT WEITER"))
        #expect(text.contains(folder.lastPathComponent))
    }

    @Test func aSessionOfTheInterpreterRunsWhatWasTyped() {
        #expect(CodeRunner.pythonProgram(">>> for i in (1, 2):\n...     print(i)\n...\n1\n2\n>>> i") == "for i in (1, 2):\n    print(i)\n\ni\n")
        #expect(CodeRunner.pythonProgram("print('>>> ')") == "print('>>> ')\n")
    }

    @Test func foldersArePrivateAndGoAway() throws {
        let made = try CodeRunner.newFolder()
        let mode = try FileManager.default.attributesOfItem(atPath: made.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
        try FileManager.default.removeItem(at: made)

        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try CodeRunner.page("x", in: folder)
        CodeRunner.clear(olderThan: 3600, in: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
        CodeRunner.clear(in: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    /// Models and agents must not be able to start code: the play button is for the person only.
    @Test @MainActor func noActionRunsCode() {
        let ids = ActionRegistry.standard().descriptors.map(\.id)
        #expect(!ids.contains { $0.contains("code.run") || $0.contains("python.run") || $0.contains("code.execute") })
    }

    @Test @MainActor func theSettingsKeepBrowserAndQuestion() {
        _ = TestApp.model()
        #expect(CodeRunner.asksBeforePython)
        CodeRunner.asksBeforePython = false
        #expect(!CodeRunner.asksBeforePython)
        CodeRunner.asksBeforePython = true
        CodeBrowser.chosenID = "app.gibt.es.nicht"
        #expect(CodeBrowser.chosen == nil)
        CodeBrowser.chosenID = "com.apple.Safari"
        #expect(CodeBrowser.chosen?.name == "Safari")
        CodeBrowser.chosenID = nil
        #expect(CodeBrowser.chosenID == nil)
        #expect(CodeBrowser.installed.contains { $0.id == "com.apple.Safari" })
    }

    @Test @MainActor func markdownOpensInAWindowOfItsOwn() {
        _ = NSApplication.shared
        #expect(CodePreviewWindow.title(of: "Text\n\n## Ein **Plan**") == "Vorschau: Ein Plan")
        let first = CodePreviewWindow.show("# Eins"), second = CodePreviewWindow.show("# Zwei")
        #expect(first !== second && first.isVisible && second.isVisible)
        CodePreviewWindow.closeAll()
        #expect(!first.isVisible && !second.isVisible)
    }
}
