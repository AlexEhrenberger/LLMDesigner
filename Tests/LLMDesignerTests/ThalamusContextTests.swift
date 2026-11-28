import Foundation
import Testing
@testable import LLMDesigner

/// A memory's symbol and the person's note on it ("ist fiktiv"): stored, kept, and read by the persona.
@MainActor
@Suite("Thalamus: Kontext und Symbol")
struct ThalamusContextTests {
    private func memory(title: String = "Der Roman", category: String = "Freizeit", keywords: [String] = ["Kapitel"]) -> ThalamusMemory {
        ThalamusMemory(title: title, category: category, summary: "Der Nutzer hat erzählt, dass seine Heldin im dritten Kapitel stirbt.",
                       keywords: keywords, feelings: [], firstDate: Date(), lastDate: Date(), mentions: 2, chatIDs: [UUID()])
    }

    @Test func symbolFollowsTheTopicUnlessChosen() {
        #expect(ThalamusSymbols.symbol(category: "Studium") == "graduationcap")
        #expect(ThalamusSymbols.symbol(category: "Gesundheit") == "cross.case")
        #expect(ThalamusSymbols.symbol(category: "Unbekanntes", title: "Mein Roman") == "books.vertical", "the title helps when the topic says nothing")
        #expect(ThalamusSymbols.symbol(category: "Ganz anders") == ThalamusSymbols.fallback)
        var chosen = memory(category: "Studium")
        #expect(chosen.displaySymbol == "graduationcap")
        chosen.symbol = "star"
        #expect(chosen.displaySymbol == "star")
        #expect(ThalamusSymbols.choices.contains("books.vertical"))
        #expect(Set(ThalamusSymbols.choices).count == ThalamusSymbols.choices.count)
    }

    @Test func thePersonaReadsTheNote() {
        var item = memory()
        #expect(!ThalamusRecall.text(of: item).contains("angemerkt"))
        item.context = "  Diese Erinnerung behandelt meinen Roman und ist fiktiv  "
        let text = ThalamusRecall.text(of: item)
        #expect(text.contains("Dazu hat dein Gegenüber angemerkt: Diese Erinnerung behandelt meinen Roman und ist fiktiv"))
        // The note comes right after the story, before the feelings.
        let story = try! #require(text.range(of: "stirbt."))
        let note = try! #require(text.range(of: "angemerkt"))
        #expect(story.upperBound <= note.lowerBound)
        item.context = "   "
        #expect(item.contextNote == nil)
    }

    @Test func oldFilesStillReadAndNewFieldsSurviveARoundTrip() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // A memory as files before this change hold it: no context, no symbol.
        var old = try JSONSerialization.jsonObject(with: encoder.encode(memory())) as! [String: Any]
        old.removeValue(forKey: "context")
        old.removeValue(forKey: "symbol")
        let read = try decoder.decode(ThalamusMemory.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(read.context == nil && read.symbol == nil)

        var item = memory()
        item.context = "fiktiv"
        item.symbol = "books.vertical"
        let back = try decoder.decode(ThalamusMemory.self, from: encoder.encode(item))
        #expect(back.context == "fiktiv")
        #expect(back.symbol == "books.vertical")
    }

    @Test func theEditorChangesNoteAndSymbol() throws {
        let app = TestApp.model()
        let persona = UUID()
        let made = memory()
        app.thalamus[persona] = ThalamusLibrary(memories: [made])
        defer {
            app.thalamus[persona] = nil
            try? FileManager.default.removeItem(at: PersonaStore.thalamusURL(of: persona).deletingLastPathComponent())
        }
        app.updateThalamusMemory(made.id, of: persona, context: "Gehört zu meinem Roman, ist fiktiv.")
        #expect(app.thalamus[persona]?.memories?.first?.context == "Gehört zu meinem Roman, ist fiktiv.")
        app.updateThalamusMemory(made.id, of: persona, symbol: .some("star"))
        #expect(app.thalamus[persona]?.memories?.first?.symbol == "star")
        #expect(app.thalamus[persona]?.memories?.first?.context == "Gehört zu meinem Roman, ist fiktiv.", "changing the symbol keeps the note")
        app.updateThalamusMemory(made.id, of: persona, context: "  ", symbol: .some(nil))
        #expect(app.thalamus[persona]?.memories?.first?.context == nil)
        #expect(app.thalamus[persona]?.memories?.first?.symbol == nil)
        // It was written to the persona's file.
        let stored = PersonaStore.loadThalamus(of: persona)
        #expect(stored.memories?.first?.id == made.id)
    }
}
