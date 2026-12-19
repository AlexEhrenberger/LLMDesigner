import Foundation
import Testing
@testable import LLMDesigner

@Suite("CodeBakery: Dateinamen, Antworten, Regeln")
struct BakeryRuleTests {
    @Test func namesStayInsideTheProject() throws {
        #expect(try BakeryPath.checked(" ./css//style.css ") == "css/style.css")
        #expect(try BakeryPath.checked("Bilder/mein logo.png") == "Bilder/mein logo.png")
        for bad in ["../a.css", "a/../../b.js", "/etc/a.txt", "~/a.css", ".git/a.txt", "a/.b.css", "C:\\a.css", "http://x/a.js", "a/b/c/d/e.css", "", "  ", "programm.sh", "ohne", "a\nb.css", "a?b.css", "bakery.command"] {
            #expect(throws: (any Error).self) { try BakeryPath.checked(bad) }
        }
        #expect(BakeryPath.pictureName("Mein Löwe (2).PNG") == "mein-loewe-2.png")
    }

    @Test func wholeFiles() {
        let answer = BakeryAnswer.parse("""
        Ich baue die Seite.

        DATEI: index.html
        ```html
        <h1>Hallo</h1>
        ```

        **style.css**
        ```css
        h1 { color: red; }
        ```
        ```js script.js
        go();
        ```
        LÖSCHEN: alt.css
        Viel Spaß!
        """)
        #expect(answer.steps == [.write(path: "index.html", text: "<h1>Hallo</h1>\n"), .write(path: "style.css", text: "h1 { color: red; }\n"),
                                 .write(path: "script.js", text: "go();\n"), .delete(path: "alt.css")])
        #expect(answer.words == "Ich baue die Seite.\n\nViel Spaß!")
    }

    /// An example in the talk isn't a file, and a file that was cut off isn't taken.
    @Test func examplesAndCutOffFiles() {
        let talk = BakeryAnswer.parse("So geht das:\n```css\na { b: c; }\n```\nIn style.css steht es schon.")
        #expect(talk.steps.isEmpty)
        #expect(talk.words.contains("a { b: c; }"))
        let cut = BakeryAnswer.parse("DATEI: script.js\n```js\nlet a = 1;\nlet b")
        #expect(cut.steps.isEmpty)
        #expect(cut.unfinished == "script.js")
        #expect(cut.unfinishedLines == 2)
    }

    @Test func pieces() {
        let answer = BakeryAnswer.parse("DATEI: a.js\n```js\n<<<<<<< SUCHEN\nlet a = 1;\n=======\nlet a = 2;\nlet c = 3;\n>>>>>>> ERSETZEN\n```")
        guard case .edit("a.js", let edits)? = answer.steps.first else { return #expect(Bool(false)) }
        #expect(BakeryRules.applying(edits, to: "  let a = 1;\nlet b = 1;") == "let a = 2;\nlet c = 3;\nlet b = 1;")
        // Twice there, or not at all: nothing is guessed.
        #expect(BakeryRules.applying(edits, to: "let a = 1;\nlet a = 1;") == nil)
        #expect(BakeryRules.applying(edits, to: "let b = 1;") == nil)
        let open = BakeryAnswer.parse("DATEI: a.js\n```js\n<<<<<<< SUCHEN\nlet a = 1;\n=======\nlet a = 2;\n```")
        guard case .edit(_, let half)? = open.steps.first else { return #expect(Bool(false)) }
        #expect(BakeryRules.applying(half, to: "let a = 1;") == nil)
    }

    @Test func packagesFromTheWebAreFound() {
        let found: [(String, BakeryFileKind)] = [
            ("<script src=\"https://cdn.example.org/x.js\"></script>", .html), ("<SCRIPT defer SRC='//cdn.example.org/x.js'></SCRIPT>", .html),
            ("<link href=\"https://fonts.example.org/a\" rel=\"stylesheet\">", .html), ("<style>@import url(https://x.example/a.css);</style>", .html),
            ("@import 'https://x.example/a.css';", .css), ("import x from 'https://x.example/a.js'", .javascript), ("await import(\"https://x.example/a.js\")", .javascript),
        ]
        for (text, kind) in found { #expect(BakeryRules.externalPackage(in: text, kind: kind) != nil, "\(text)") }
        #expect(BakeryRules.externalPackage(in: "<script src=\"script.js\"></script><a href=\"https://example.org\">Link</a><link rel=\"stylesheet\" href=\"style.css\">", kind: .html) == nil)
    }

    @Test func leftOutPartsAreFound() {
        for text in ["a\n/* ... Rest bleibt unverändert ... */", "// ... bestehender Code ...", "<!-- restlicher Inhalt wie bisher -->", "  // ... existing code ..."] {
            #expect(BakeryRules.leavesOut(text), "\(text)")
        }
        for text in ["const [a, ...rest] = b;", "/* Rest der Division */", "f(...rest)", "// Punkte bleiben erhalten"] { #expect(!BakeryRules.leavesOut(text), "\(text)") }
    }

    @Test func recordKeepsItsFormat() throws {
        let store = RecordStore<CodeBakery>(directory: URL(fileURLWithPath: "/tmp"), root: "bakery", layout: .folder("bakery"))
        var bakery = CodeBakery(title: "Memory")
        bakery.messages = [BakeryMessage(role: .ki, text: "Fertig.", changes: [BakeryChange(path: "index.html", kind: .neu)], time: Date(timeIntervalSince1970: 1_000))]
        bakery.createdAt = Date(timeIntervalSince1970: 1_000)
        bakery.updatedAt = bakery.createdAt
        #expect(try store.decode(store.encode(bakery)) == bakery)
        let sparse = try store.decode(Data("{\"bakery\":{\"titel\":\"X\"}}".utf8))
        #expect(sparse.title == "X" && sparse.messages.isEmpty)
    }

    @Test func theModelHearsWhatItCannotSee() {
        let files = [BakeryFile(path: "index.html", kind: .html, text: "<p>kurz</p>"), BakeryFile(path: "gross.js", kind: .javascript, text: String(repeating: "x", count: 500)), BakeryFile(path: "Bilder/a.png", kind: .picture)]
        let project = BakeryPrompt.project(title: "T", files: files, openPath: "index.html", pictureSize: { _ in CGSize(width: 20, height: 10) }, budget: 100)
        #expect(project.omitted == ["gross.js"])
        #expect(project.text.contains("<p>kurz</p>") && !project.text.contains("xxxx") && project.text.contains("20 × 10"))
        let turns = BakeryPrompt.history([BakeryMessage(role: .ki, text: "a"), BakeryMessage(role: .person, text: "b"), BakeryMessage(role: .person, text: "c"), BakeryMessage(role: .ki, text: "d")])
        #expect(turns.map(\.role) == ["user", "assistant"])
        // The note on what was put in never stands in the model's own words, or it writes such notes instead of files.
        let noted = BakeryPrompt.history([BakeryMessage(role: .person, text: "b"), BakeryMessage(role: .ki, text: "d", changes: [BakeryChange(path: "index.html", kind: .neu)])])
        #expect(noted.map(\.role) == ["user", "assistant", "user"])
        #expect(noted[1].content == "d" && noted[2].content.contains("index.html neu"))
    }
}

@MainActor
@Suite("CodeBakery: Dateien")
struct BakeryLibraryTests {
    private func library() throws -> (BakeryLibrary, UUID, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Bakery-\(UUID().uuidString)")
        let library = BakeryLibrary(directory: folder)
        return (library, library.create(title: "Test").id, folder)
    }

    private func disk(_ path: String, _ library: BakeryLibrary, _ id: UUID) -> String? { try? String(contentsOf: library.url(path, in: id), encoding: .utf8) }

    @Test func filesAreRealFiles() throws {
        let (library, id, folder) = try library()
        #expect(try library.write("<p>a</p>", to: "index.html", in: id).kind == .neu)
        try library.write("a{}", to: "css/style.css", in: id)
        #expect(disk("css/style.css", library, id) == "a{}")
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(id.uuidString)/bakery.json").path))
        // Another case is the same file here.
        #expect(try library.write("<p>b</p>", to: "Index.html", in: id) == BakeryChange(path: "index.html", kind: .geaendert))
        #expect(library.pendingSaveIDs.contains(id))
        library.saveAll()
        #expect(disk("index.html", library, id) == "<p>b</p>")
        #expect(library.files(of: id).map(\.path) == ["index.html", "css/style.css"])
        // A second look at the same folder finds the same project.
        let again = BakeryLibrary(directory: folder)
        again.loadIfNeeded()
        #expect(again.bakery(id)?.title == "Test")
        #expect(again.files(of: id) == library.files(of: id))
    }

    @Test func changesFromOutsideAndUnsavedOnes() throws {
        let (library, id, _) = try library()
        try library.write("alt", to: "a.txt", in: id)
        try library.write("alt", to: "b.txt", in: id)
        try "von außen".write(to: library.url("a.txt", in: id), atomically: true, encoding: .utf8)
        try "von außen".write(to: library.url("b.txt", in: id), atomically: true, encoding: .utf8)
        library.type("getippt", into: "b.txt", in: id)
        library.refresh(id)
        #expect(library.file("a.txt", in: id)?.text == "von außen")
        #expect(library.file("b.txt", in: id)?.text == "getippt")
        library.discardPendingSave(id)
        #expect(library.file("b.txt", in: id)?.text == "von außen")
    }

    @Test func renameMovesAndProtects() throws {
        let (library, id, _) = try library()
        try library.write("x", to: "css/a.css", in: id)
        try library.write("y", to: "b.css", in: id)
        #expect(throws: BakeryError.exists("b.css")) { try library.rename("css/a.css", to: "B.css", in: id) }
        #expect(throws: (any Error).self) { try library.rename("b.css", to: "../b.css", in: id) }
        #expect(throws: (any Error).self) { try library.rename("b.css", to: "b.png", in: id) }
        #expect(try library.rename("css/a.css", to: "neu/a.css", in: id) == "neu/a.css")
        #expect(disk("neu/a.css", library, id) == "x")
        // The empty folder goes with its last file.
        #expect(!FileManager.default.fileExists(atPath: library.url("css", in: id).path))
        #expect(try library.rename("b.css", to: "B.css", in: id) == "B.css")
    }

    @Test func linksLeadNowhere() throws {
        let (library, id, folder) = try library()
        let outside = folder.appendingPathComponent("draussen")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try "geheim".write(to: outside.appendingPathComponent("geheim.txt"), atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: library.url("css", in: id), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: library.url("geheim.txt", in: id), withDestinationURL: outside.appendingPathComponent("geheim.txt"))
        library.refresh(id)
        #expect(library.files(of: id).isEmpty)
        #expect(throws: (any Error).self) { try library.write("x", to: "css/a.css", in: id) }
        #expect(throws: (any Error).self) { try library.write("x", to: "geheim.txt", in: id) }
        #expect(try String(contentsOf: outside.appendingPathComponent("geheim.txt"), encoding: .utf8) == "geheim")
    }

    @Test func picturesAndLimits() throws {
        let (library, id, _) = try library()
        #expect(try library.addPicture(Data([1, 2]), named: "Mein Bild.PNG", in: id) == "Bilder/mein-bild.png")
        #expect(try library.addPicture(Data([1, 2]), named: "mein bild.png", in: id) == "Bilder/mein-bild-2.png")
        #expect(throws: (any Error).self) { try library.addPicture(Data([1]), named: "a.pdf", in: id) }
        #expect(throws: BakeryError.notText("Bilder/mein-bild.png")) { try library.write("x", to: "Bilder/mein-bild.png", in: id) }
        #expect(throws: BakeryError.tooLarge("a.txt")) { try library.write(String(repeating: "a", count: BakeryLibrary.textLimit + 1), to: "a.txt", in: id) }
    }

    /// The browser gets a copy: what was removed is gone there, umlauts are marked as UTF-8.
    @Test func theSiteForTheBrowser() throws {
        let (library, id, folder) = try library()
        try library.write("<p>ä</p>", to: "index.html", in: id)
        try library.write("a{}", to: "css/style.css", in: id)
        try library.addPicture(Data([1, 2]), named: "a.png", in: id)
        let target = folder.appendingPathComponent("Seite")
        let page = try CodeRunner.site(library.files(of: id), page: "index.html", id: id, pictures: library.projectURL(id), in: target)
        #expect(try Data(contentsOf: page).starts(with: [0xEF, 0xBB, 0xBF]))
        let root = page.deletingLastPathComponent()
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Bilder/a.png").path))
        _ = try CodeRunner.site(library.files(of: id).filter { $0.kind == .html }, page: "index.html", id: id, pictures: library.projectURL(id), in: target)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("css").path))
    }
}
