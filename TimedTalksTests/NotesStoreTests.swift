import Foundation
import Testing
@testable import TimedTalks

@MainActor
struct NotesStoreTests {
    private let repository = TestRepository()

    /// By default no save happens by itself during a test.
    private func loadedStore(saveDelay: Duration = .seconds(3600)) async -> NotesStore {
        let store = NotesStore(saveDelay: saveDelay) { [repository] in repository }
        await store.load()
        return store
    }

    private func createNote(_ text: String, in store: NotesStore) throws -> Note.ID {
        store.createNote()
        let id = try #require(store.selection)
        store.replaceText(of: id, with: text)
        return id
    }

    // MARK: - Loading

    @Test func notesAreSortedByLastChange() async throws {
        for day in [2, 3, 1] {
            try await repository.save(Note(
                createdAt: Date(timeIntervalSince1970: Double(day) * 86400), lines: [NoteLine(text: "\(day)")]))
        }
        let store = await loadedStore()
        #expect(store.titles == ["3", "2", "1"])
        store.replaceText(of: store.notes[2].id, with: "1 changed")
        #expect(store.titles == ["1 changed", "3", "2"])
    }

    @Test func loadingCanBeRepeatedAfterAFailure() async throws {
        await repository.fail(true)
        let store = await loadedStore()
        guard case .failed = store.state else { Issue.record("The state is \(store.state)"); return }
        store.createNote()
        #expect(store.notes.isEmpty)

        await repository.fail(false)
        await store.load()
        #expect(store.state == .loaded)
    }

    @Test func notesSurviveARestart() async throws {
        let store = await loadedStore()
        _ = try createNote("# Talk\nHello", in: store)
        await store.flush()
        let restarted = await loadedStore()
        #expect(restarted.notes == store.notes)
    }

    // MARK: - Saving

    @Test func editsAreSavedTogetherAfterADelay() async throws {
        let store = await loadedStore(saveDelay: .milliseconds(100))
        let id = try createNote("a", in: store)
        store.replaceText(of: id, with: "ab")
        store.replaceText(of: id, with: "abc")
        #expect(await repository.log.isEmpty)
        while await repository.log.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await repository.log == ["save abc"])
    }

    @Test func flushWritesPendingEdits() async throws {
        let store = await loadedStore()
        _ = try createNote("a", in: store)
        await store.flush()
        await store.flush()
        #expect(await repository.log == ["save a"])
    }

    @Test func leavingANoteSavesIt() async throws {
        let store = await loadedStore()
        _ = try createNote("a", in: store)
        store.select(nil)
        // Before the flush, which would save it too.
        while await repository.log.isEmpty { await Task.yield() }
        #expect(await repository.log == ["save a"])
    }

    @Test func writesStayInOrder() async throws {
        let store = await loadedStore()
        let id = try createNote("0", in: store)
        // Later writes are faster, so they would overtake the earlier ones.
        await repository.delayWrites([.milliseconds(60), .milliseconds(30), .zero])
        async let first: Void = store.flush()
        await Task.yield()
        store.replaceText(of: id, with: "1")
        async let second: Void = store.flush()
        await Task.yield()
        store.replaceText(of: id, with: "2")
        await store.flush()
        _ = await (first, second)
        #expect(await repository.log == ["save 0", "save 1", "save 2"])
    }

    @Test func anUnchangedTextIsNotSaved() async throws {
        let store = await loadedStore()
        let id = try createNote("a", in: store)
        await store.flush()
        let modified = store.note(id: id)?.modifiedAt
        store.replaceText(of: id, with: "a")
        await store.flush()
        #expect(await repository.log == ["save a"])
        #expect(store.note(id: id)?.modifiedAt == modified)
    }

    @Test func aFailedSaveIsReportedAndRepeated() async throws {
        let store = await loadedStore()
        let id = try createNote("a", in: store)
        await repository.fail(true)
        await store.flush()
        guard case .notSaved = store.problem else { Issue.record("No problem reported"); return }
        #expect(store.note(id: id)?.markdown == "a")

        await repository.fail(false)
        await store.flush()
        #expect(await repository.log == ["save a"])
    }

    // MARK: - Blank notes

    @Test func aBlankNoteIsNeverSaved() async throws {
        let store = await loadedStore()
        store.createNote()
        #expect(store.notes.count == 1)
        await store.flush()
        store.select(nil)
        await store.flush()
        #expect(store.notes.isEmpty)
        #expect(await repository.log.isEmpty)
    }

    @Test func creatingAnotherNoteDiscardsTheBlankOne() async throws {
        let store = await loadedStore()
        store.createNote()
        let first = store.selection
        store.createNote()
        #expect(store.notes.count == 1)
        #expect(store.selection == store.notes[0].id)
        #expect(store.selection != first)
    }

    @Test func aNewNoteThatWasEmptiedAgainIsDiscarded() async throws {
        let store = await loadedStore()
        let id = try createNote("a", in: store)
        store.replaceText(of: id, with: "")
        await store.flush()
        #expect(await repository.log.isEmpty)

        store.replaceText(of: id, with: "b")
        await store.flush()
        store.replaceText(of: id, with: "")
        store.select(nil)
        await store.flush()
        #expect(store.notes.isEmpty)
        #expect(await repository.log == ["save b", "delete"])
    }

    @Test func anOlderNoteIsKeptWhenEmptied() async throws {
        let store = await loadedStore()
        let id = try createNote("a", in: store)
        store.select(nil)
        store.select(id)
        store.replaceText(of: id, with: "")
        store.select(nil)
        await store.flush()
        #expect(store.notes.map(\.id) == [id])
        #expect(await repository.log == ["save a", "save "])
    }

    @Test func aNoteWithOnlyATimestampIsSaved() async throws {
        let store = await loadedStore()
        store.createNote()
        let id = try #require(store.selection)
        store.edit(id) { $0 = Note(id: id, createdAt: $0.createdAt, lines: [NoteLine(timestamp: TalkTimestamp(minutes: 1))]) }
        store.select(nil)
        await store.flush()
        #expect(store.notes.count == 1)
        #expect(await repository.log == ["save "])
    }

    // MARK: - Deleting

    @Test func deletingDropsThePendingSave() async throws {
        let store = await loadedStore(saveDelay: .milliseconds(20))
        let id = try createNote("a", in: store)
        await store.flush()
        store.replaceText(of: id, with: "b")
        store.delete(id)
        try await Task.sleep(for: .milliseconds(100))
        await store.flush()
        #expect(store.selection == nil)
        #expect(store.notes.isEmpty)
        #expect(await repository.log == ["save a", "delete"])
        #expect(try await repository.loadAll().isEmpty)
    }

    @Test func deletingWaitsForARunningSave() async throws {
        let store = await loadedStore()
        let id = try createNote("a", in: store)
        await repository.delayWrites([.milliseconds(50)])
        async let save: Void = store.flush()
        await Task.yield()
        store.delete(id)
        await store.flush()
        await save
        #expect(try await repository.loadAll().isEmpty)
    }

    @Test func aNoteThatCouldNotBeDeletedComesBack() async throws {
        let store = await loadedStore()
        let id = try createNote("a", in: store)
        await store.flush()
        await repository.fail(true)
        store.delete(id)
        #expect(store.notes.isEmpty)
        await store.flush()
        #expect(store.notes.map(\.id) == [id])
        guard case .notDeleted = store.problem else { Issue.record("No problem reported"); return }
    }

    @Test func unreadableNotesAreListedButNotEdited() async throws {
        let unreadable = UnreadableNote(id: UUID(), modifiedAt: .now)
        await repository.add(.unreadable(unreadable))
        let store = await loadedStore()
        store.select(unreadable.id)
        store.replaceText(of: unreadable.id, with: "a")
        store.select(nil)
        await store.flush()
        #expect(store.notes == [.unreadable(unreadable)])
        #expect(await repository.log.isEmpty)
    }
}

private extension NotesStore {
    var titles: [String] { notes.compactMap { note(id: $0.id)?.title } }

    func replaceText(of id: Note.ID, with text: String) {
        edit(id) { $0.replaceText(with: text) }
    }
}

/// Keeps notes in memory and logs what is written.
private actor TestRepository: NotesRepository {
    private struct Failure: Error {}

    private(set) var log: [String] = []
    private var notes: [Note.ID: StoredNote] = [:]
    private var fails = false
    private var delays: [Duration] = []

    func fail(_ fails: Bool) { self.fails = fails }
    func delayWrites(_ delays: [Duration]) { self.delays = delays }
    func add(_ note: StoredNote) { notes[note.id] = note }

    func loadAll() throws -> [StoredNote] {
        if fails { throw Failure() }
        return Array(notes.values)
    }

    func save(_ note: Note) async throws {
        try await beginWrite()
        log.append("save \(note.markdown)")
        notes[note.id] = .readable(note)
    }

    func delete(id: Note.ID) async throws {
        try await beginWrite()
        log.append("delete")
        notes[id] = nil
    }

    func externalChanges() -> AsyncStream<ExternalNoteChange> { AsyncStream { $0.finish() } }

    private func beginWrite() async throws {
        if fails { throw Failure() }
        if !delays.isEmpty { try await Task.sleep(for: delays.removeFirst()) }
    }
}
