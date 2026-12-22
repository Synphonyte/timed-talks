import Foundation
import SwiftData
import Testing
@testable import TimedTalks

/// With a data store in a temporary file, so that it can be opened again.
struct NotesRepositoryTests {
    private let configuration = ModelConfiguration(
        url: URL.temporaryDirectory.appending(path: "NotesRepositoryTests-\(UUID()).store"), cloudKitDatabase: .none)

    private let note = Note(
        // Whole seconds, so that rounding in the store does not matter.
        createdAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
        lines: [NoteLine(text: "# Intro"), NoteLine(text: "Say hello", timestamp: TalkTimestamp(minutes: 1))])

    private func container() throws -> ModelContainer {
        try ModelContainer(for: NoteRecord.self, configurations: configuration)
    }

    @Test func aNoteSurvivesReopening() async throws {
        try await SwiftDataNotesRepository.open(configuration).save(note)
        #expect(try await SwiftDataNotesRepository.open(configuration).loadAll() == [.readable(note)])
    }

    @Test func savingAgainUpdatesTheNote() async throws {
        let repository = try await SwiftDataNotesRepository.open(configuration)
        try await repository.save(note)
        var changed = note
        changed.replaceText(with: "# Intro\nSay goodbye")
        try await repository.save(changed)
        #expect(try await repository.loadAll() == [.readable(changed)])
    }

    @Test func deletingRemovesOnlyThatNote() async throws {
        let repository = try await SwiftDataNotesRepository.open(configuration)
        let other = Note(createdAt: note.createdAt, lines: [NoteLine(text: "Other")])
        try await repository.save(note)
        try await repository.save(other)
        try await repository.delete(id: note.id)
        try await repository.delete(id: UUID())
        #expect(try await repository.loadAll() == [.readable(other)])
    }

    @Test func anUnreadableNoteIsKeptUnchanged() async throws {
        let container = try container()
        let damaged = Data(#"{"schemaVersion": 99, "lines": "different"}"#.utf8)
        let context = ModelContext(container)
        let record = try NoteRecord(note)
        record.linesData = damaged
        context.insert(record)
        try context.save()

        let repository = SwiftDataNotesRepository(modelContainer: container)
        let readable = Note(createdAt: note.createdAt)
        try await repository.save(readable)
        #expect(try await Set(repository.loadAll()) == [
            .readable(readable), .unreadable(UnreadableNote(id: note.id, modifiedAt: note.modifiedAt)),
        ])
        await #expect(throws: NotesRepositoryError.self) { try await repository.save(note) }
        let stored = try ModelContext(container).fetch(FetchDescriptor<NoteRecord>())
        #expect(stored.first { $0.id == note.id }?.linesData == damaged)
    }

    /// Another context without the app's transaction author stands in for a synced device.
    @Test(.timeLimit(.minutes(1)))
    func onlyChangesOfOtherDevicesAreReported() async throws {
        let container = try container()
        let repository = SwiftDataNotesRepository(modelContainer: container)
        try await repository.save(note)
        _ = try await repository.loadAll()
        var changes = try await repository.externalChanges().makeAsyncIterator()

        let own = Note(createdAt: note.createdAt, lines: [NoteLine(text: "Own")])
        try await repository.save(own)

        let context = ModelContext(container)
        let added = Note(createdAt: note.createdAt, lines: [NoteLine(text: "Added")])
        context.insert(try NoteRecord(added))
        try context.save()
        #expect(await changes.next() == .changed(.readable(added)))

        let id = note.id
        let record = try #require(try context.fetch(
            FetchDescriptor<NoteRecord>(predicate: #Predicate { $0.id == id })).first)
        var changed = note
        changed.replaceText(with: "Changed")
        try record.update(from: changed)
        try context.save()
        #expect(await changes.next() == .changed(.readable(changed)))

        context.delete(record)
        try context.save()
        #expect(await changes.next() == .deleted(note.id))
    }
}
