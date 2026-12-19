import AppKit
import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

extension ActionSuites {
@MainActor
@Suite("CodeBakery: Actions und KI", .serialized)
struct BakeryActionTests {
    let h = ActionHarness()

    private func bakery(_ files: [String: String] = [:]) throws -> UUID {
        let made = h.app.newBakery(title: "Projekt \(UUID().uuidString.prefix(6))", open: false)
        for (path, text) in files { try h.app.bakeries.write(text, to: path, in: made.id) }
        return made.id
    }

    private func text(_ path: String, _ id: UUID) -> String? { h.app.bakeries.file(path, in: id)?.text }

    @Test func containersAreMadeRenamedAndDeleted() async throws {
        let title = "Memory \(UUID().uuidString.prefix(6))"
        let made = try await h.call("bakery.create", ["title": .string(title)])
        let id = try #require(made["id"]?.stringValue.flatMap(UUID.init(uuidString:)))
        let list = try await h.call("bakery.list", ["query": .string(title)])
        #expect(list["bakeries"]?.arrayValue?.first?["id"]?.stringValue == id.uuidString)
        try await h.call("bakery.rename", ["bakery": .string(title), "title": "Neuer Name"])
        #expect(h.app.bakeries.bakery(id)?.title == "Neuer Name")
        try await h.call("writer.edit.undo")
        #expect(h.app.bakeries.bakery(id)?.title == title)

        try await h.call("bakery.file.write", ["bakery": .string(id.uuidString), "file": "index.html", "text": "<p>a</p>"])
        try await h.call("bakery.delete", ["bakery": .string(id.uuidString)])
        #expect(h.app.bakeries.bakery(id) == nil)
        #expect(await h.errorCode("bakery.read", ["bakery": .string(id.uuidString)]) == RPCError.notFoundCode)
        try await h.call("writer.edit.undo")
        #expect(text("index.html", id)?.contains("<p>a</p>") == true)
        #expect(await h.errorCode("bakery.create", ["title": " "]) == RPCError.invalidParamsCode)
    }

    @Test func filesAreWrittenReadAndTakenBack() async throws {
        let id = try bakery()
        let ref = JSONValue.string(id.uuidString)
        try await h.call("bakery.file.write", ["bakery": ref, "file": "style.css", "text": "a{color:red}"])
        // Laid out on the way in.
        let read = try await h.call("bakery.file.read", ["bakery": ref, "file": "style.css"])
        #expect(read["text"]?.stringValue == "a {\n  color: red\n}")
        try await h.call("bakery.file.replace", ["bakery": ref, "file": "style.css", "search": "color: red", "replacement": "color: blue;"])
        #expect(text("style.css", id)?.contains("blue") == true)
        #expect(await h.errorCode("bakery.file.replace", ["bakery": ref, "file": "style.css", "search": "fehlt", "replacement": "x"]) == RPCError.invalidParamsCode)
        try await h.call("writer.edit.undo")
        #expect(text("style.css", id)?.contains("red") == true)
        try await h.call("bakery.file.rename", ["bakery": ref, "file": "style.css", "name": "css/haupt.css"])
        #expect(text("css/haupt.css", id) != nil)
        try await h.call("bakery.file.delete", ["bakery": ref, "file": "css/haupt.css"])
        #expect(text("css/haupt.css", id) == nil)
        try await h.call("writer.edit.undo")
        #expect(text("css/haupt.css", id)?.contains("red") == true)
        let summary = try await h.call("bakery.read", ["bakery": ref])
        #expect(summary["files"]?.arrayValue?.count == 1)
    }

    @Test func formatAndUndo() async throws {
        let id = try bakery(["script.js": "if(a){b()}", "style.css": "a {}"])
        let result = try await h.call("bakery.format", ["bakery": .string(id.uuidString)])
        #expect(result["changed"]?.arrayValue?.compactMap(\.stringValue) == ["script.js"])
        #expect(text("script.js", id) == "if (a) {\n  b()\n}")
        try await h.call("writer.edit.undo")
        #expect(text("script.js", id) == "if(a){b()}")
    }

    /// The rules hold for every caller, whatever a prompt said.
    @Test func rulesForAgents() async throws {
        let id = try bakery(["index.html": "<p>a</p>"])
        let ref = JSONValue.string(id.uuidString)
        for (file, text) in [("../boese.html", "x"), ("start.command", "x"), ("index.html", "<script src=\"https://cdn.example.org/x.js\"></script>"), ("index.html", "<!-- Rest wie bisher -->"), ("a.css", " ")] {
            #expect(await h.errorCode("bakery.file.write", ["bakery": ref, "file": .string(file), "text": .string(text)]) == RPCError.invalidParamsCode, "\(file)")
        }
        #expect(text("index.html", id) == "<p>a</p>")
        #expect(h.registry.descriptor("bakery.file.read")?.security.readsUntrusted == true)
        #expect(h.registry.descriptor("bakery.delete")?.security.effect == .destructive)
        // Starting a project is the person's alone.
        #expect(!h.registry.descriptors.contains { $0.id.hasPrefix("bakery.") && ["play", "run", "start"].contains(where: $0.id.contains) })
    }

    @Test func picturesComeInWithConsent() async throws {
        let id = try bakery()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Testbild \(UUID().uuidString.prefix(4)).png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: file)
        let added = try await h.call("bakery.image.add", ["bakery": .string(id.uuidString), "path": .string(file.path)])
        let path = try #require(added["message"]?.stringValue)
        #expect(path.hasPrefix("Bilder/testbild-"))
        #expect(h.app.bakeries.file(path, in: id)?.kind == .picture)
        try await h.call("writer.edit.undo")
        #expect(h.app.bakeries.file(path, in: id) == nil)
        let run = "agent-\(UUID().uuidString)"
        h.registry.runState(id: run, channel: .agent).approval = .allowWrites
        h.registry.approval.agentPresenter = { _ in false }
        #expect(await h.errorCode("bakery.image.add", ["bakery": .string(id.uuidString), "path": .string(file.path)], channel: .agent, run: run) == RPCError.deniedCode)
    }

    @Test func theStudioOpensAndCloses() async throws {
        let id = try bakery(["index.html": "<p>a</p>", "style.css": "a {}"])
        try await h.call("bakery.studio.open", ["bakery": .string(id.uuidString), "file": "style.css"])
        #expect(h.app.bakeryStudioOpen && h.app.selectedBakeryID == id && h.app.activeApplication == .bakery)
        #expect(h.app.shownBakeryFile(id)?.path == "style.css")
        #expect(h.app.openHomeItem == RecentItem.Key(kind: .bakery, id: id))
        #expect(h.app.bakeryPage(id) == "index.html")
        try await h.call("bakery.studio.close")
        #expect(!h.app.bakeryStudioOpen)
    }

    // MARK: The model

    private func bake(_ id: UUID, _ order: String, _ script: [FakeLLMServer.Turn]) async throws -> FakeLLMServer {
        let server = try FakeLLMServer(script: script)
        let old = h.app.endpoint
        h.app.endpoint = server.endpoint
        await h.app.refreshModels()
        defer { h.app.endpoint = old; server.stop() }
        h.app.bake(id, order: order)
        await h.app.bakeries.tasks[id]?.value
        return server
    }

    @Test func anOrderBecomesFilesAndCanBeTakenBack() async throws {
        let id = h.app.newBakery(open: false).id
        try h.app.bakeries.write("a {}", to: "alt.css", in: id)
        let server = try await bake(id, "Bau eine Seite", [.text("""
        Ich baue eine Seite.

        DATEI: index.html
        ```html
        <!DOCTYPE html><html><head><title>Bäckerei &amp; Café</title></head><body><h1>Hallo</h1></body></html>
        ```
        LÖSCHEN: alt.css
        """)])
        let prompt = server.requests.last?["messages"]?.jsonLine() ?? ""
        #expect(prompt.contains("alt.css") && prompt.contains("Bau eine Seite"))
        let answer = try #require(h.app.bakeries.bakery(id)?.messages.last)
        #expect(answer.text == "Ich baue eine Seite.")
        #expect(answer.changes == [BakeryChange(path: "index.html", kind: .neu), BakeryChange(path: "alt.css", kind: .geloescht)])
        #expect(answer.problem == nil)
        #expect(text("index.html", id)?.contains("    <h1>Hallo</h1>") == true)
        // Named after its page, and the page is shown.
        #expect(h.app.bakeries.bakery(id)?.title == "Bäckerei & Café")
        #expect(h.app.shownBakeryFile(id)?.path == "index.html")

        try h.app.toggleBakeryChange(answer.id, in: id)
        #expect(text("index.html", id) == nil && text("alt.css", id) == "a {}")
        try h.app.toggleBakeryChange(answer.id, in: id)
        #expect(text("index.html", id) != nil && text("alt.css", id) == nil)
        // Work done since isn't thrown away without asking.
        h.app.bakeries.type("<p>meins</p>", into: "index.html", in: id)
        #expect(throws: BakeryError.changedSince(["index.html"])) { try h.app.toggleBakeryChange(answer.id, in: id) }
        #expect(text("index.html", id) == "<p>meins</p>")
        try h.app.toggleBakeryChange(answer.id, in: id, overwriting: true)
        #expect(text("index.html", id) == nil)
    }

    @Test func whatDoesNotFitIsAskedForOnceMore() async throws {
        let id = try bakery(["script.js": "let a = 1;\n"])
        let wrong = "DATEI: script.js\n```js\n<<<<<<< SUCHEN\nlet b = 1;\n=======\nlet b = 2;\n>>>>>>> ERSETZEN\n```\nDATEI: style.css\n```css\na { b: c; }\n```"
        let server = try await bake(id, "Ändere a", [.text("Ich ändere a.\n" + wrong), .text("DATEI: script.js\n```js\nlet a = 2;\n```")])
        #expect(server.requests.count == 2)
        #expect(server.requests.last?["messages"]?.jsonLine().contains("Suchtext") == true)
        let answer = try #require(h.app.bakeries.bakery(id)?.messages.last)
        #expect(answer.problem == nil && answer.text == "Ich ändere a.")
        #expect(Set(answer.changes.map(\.path)) == ["script.js", "style.css"])
        #expect(text("script.js", id) == "let a = 2;\n")
        // One button for both rounds.
        try h.app.toggleBakeryChange(answer.id, in: id)
        #expect(text("script.js", id) == "let a = 1;\n" && text("style.css", id) == nil)
    }

    @Test func theModelCannotLeaveTheProjectOrLoadPackages() async throws {
        let id = try bakery(["index.html": "<p>a</p>\n"])
        try h.app.bakeries.addPicture(Data([1]), named: "logo.png", in: id)
        let bad = "DATEI: index.html\n```html\n<script src=\"https://cdn.example.org/x.js\"></script>\n```\nDATEI: ../../weg.html\n```html\n<p>x</p>\n```\nDATEI: Bilder/logo.svg\n```svg\n<svg></svg>\n```"
        _ = try await bake(id, "Lade ein Paket", [.text(bad), .text(bad)])
        let answer = try #require(h.app.bakeries.bakery(id)?.messages.last)
        #expect(answer.changes.isEmpty)
        #expect(answer.problem?.contains("Paket aus dem Netz") == true)
        #expect(text("index.html", id) == "<p>a</p>\n")
        #expect(h.app.bakeries.file("Bilder/logo.png", in: id) != nil)
    }

    @Test func aTalkChangesNothing() async throws {
        let id = try bakery(["style.css": "a {}"])
        _ = try await bake(id, "Was ist Flexbox?", [.text("Ein Layout. Beispiel:\n```css\n.a { display: flex; }\n```")])
        #expect(h.app.bakeries.bakery(id)?.messages.last?.changes.isEmpty == true)
        #expect(h.app.bakeries.files(of: id).map(\.path) == ["style.css"])
        #expect(h.app.bakeries.work[id] == nil)
    }
}
}
