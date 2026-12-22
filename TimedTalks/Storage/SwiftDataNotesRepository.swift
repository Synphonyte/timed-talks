import Foundation
import Observation
import OSLog
import SwiftData

@ModelActor
actor SwiftDataNotesRepository: NotesRepository {
    /// Marks the app's own transactions in the history of the store.
    private static let author = "TimedTalks"
    private static let logger = Logger(subsystem: "com.synphonyte.TimedTalks", category: "Storage")

    /// Everything up to this transaction is known.
    private var historyToken: DefaultHistoryToken?

    /// Opens a data store away from the main actor, because a model actor works on the thread it
    /// was created on.
    @concurrent
    static func open(_ configuration: ModelConfiguration) async throws -> SwiftDataNotesRepository {
        let container = try ModelContainer(for: NoteRecord.self, configurations: configuration)
        return SwiftDataNotesRepository(modelContainer: container)
    }

    /// Opens the notes of the user.
    static func openDefault() async throws -> SwiftDataNotesRepository {
        // Off until M5. The default would sync as soon as the app has the iCloud capability.
        try await open(ModelConfiguration("Notes", cloudKitDatabase: .none))
    }

    func loadAll() throws -> [StoredNote] {
        // First the token: a change that arrives in between is then reported again, not lost.
        historyToken = try latestHistoryToken()
        let newestFirst = [SortDescriptor(\NoteRecord.modifiedAt, order: .reverse)]
        var ids = Set<UUID>()
        return try modelContext.fetch(FetchDescriptor<NoteRecord>(sortBy: newestFirst))
            // The store does not guarantee unique IDs.
            .filter { ids.insert($0.id).inserted }
            .map(Self.storedNote)
    }

    func save(_ note: Note) throws {
        try write {
            if let record = try records(id: note.id).first {
                guard (try? record.note()) != nil else { throw NotesRepositoryError.unreadableNote }
                try record.update(from: note)
            } else {
                modelContext.insert(try NoteRecord(note))
            }
        }
    }

    func delete(id: Note.ID) throws {
        try write {
            for record in try records(id: id) { modelContext.delete(record) }
        }
    }

    private func write(_ changes: () throws -> Void) throws {
        modelContext.author = Self.author
        do {
            try changes()
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    private func records(id: UUID) throws -> [NoteRecord] {
        try modelContext.fetch(FetchDescriptor(
            predicate: #Predicate<NoteRecord> { $0.id == id },
            sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]))
    }

    private static func storedNote(_ record: NoteRecord) -> StoredNote {
        do {
            return .readable(try record.note())
        } catch {
            logger.error("Note \(record.id) cannot be read: \(String(describing: error), privacy: .public)")
            return .unreadable(UnreadableNote(id: record.id, modifiedAt: record.modifiedAt))
        }
    }

    // MARK: - External changes

    func externalChanges() throws -> AsyncStream<ExternalNoteChange> {
        if historyToken == nil { historyToken = try latestHistoryToken() }
        let observer = try HistoryObserver(observedModels: [NoteRecord.self], modelContainer: modelContainer)
        let (stream, continuation) = AsyncStream.makeStream(of: ExternalNoteChange.self)
        let task = Task { [weak self] in
            // The counter also rises for the app's own saves and for bookkeeping of the sync, so
            // it only says when to look. The first value arrives at once.
            for await _ in Observations({ observer.eventCounter }) {
                guard let changes = await self?.newExternalChanges() else { break }
                for change in changes { continuation.yield(change) }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    private func newExternalChanges() -> [ExternalNoteChange] {
        do {
            var descriptor = HistoryDescriptor<DefaultHistoryTransaction>()
            if let historyToken {
                descriptor.predicate = #Predicate { $0.token > historyToken }
            }
            let transactions = try modelContext.fetchHistory(descriptor)
            let changes = try externalChanges(in: transactions)
            historyToken = transactions.last?.token ?? historyToken
            return changes
        } catch {
            // The transactions are read again with the next change.
            Self.logger.error("Changes from other devices cannot be read: \(String(describing: error), privacy: .public)")
            return []
        }
    }

    private func externalChanges(in transactions: [DefaultHistoryTransaction]) throws -> [ExternalNoteChange] {
        var changed = Set<PersistentIdentifier>()
        var deleted: [Note.ID] = []
        for transaction in transactions where transaction.author != Self.author {
            for change in transaction.changes {
                switch change {
                case .insert(let insert as DefaultHistoryInsert<NoteRecord>):
                    changed.insert(insert.changedPersistentIdentifier)
                case .update(let update as DefaultHistoryUpdate<NoteRecord>):
                    changed.insert(update.changedPersistentIdentifier)
                case .delete(let delete as DefaultHistoryDelete<NoteRecord>):
                    changed.remove(delete.changedPersistentIdentifier)
                    if let id = delete.tombstone[\.id] as? UUID {
                        deleted.append(id)
                    } else {
                        Self.logger.error("Another device deleted a note, but the history does not say which one")
                    }
                default:
                    break
                }
            }
        }
        guard !changed.isEmpty else { return deleted.map { .deleted($0) } }

        // A new context, since the one of the actor may still hold the old values.
        let records = try ModelContext(modelContainer).fetch(
            FetchDescriptor<NoteRecord>(predicate: #Predicate { changed.contains($0.persistentModelID) }))
        return deleted.map { .deleted($0) } + records.map { .changed(Self.storedNote($0)) }
    }

    private func latestHistoryToken() throws -> DefaultHistoryToken? {
        var descriptor = HistoryDescriptor<DefaultHistoryTransaction>(
            sortBy: [SortDescriptor(\.transactionIdentifier, order: .reverse)])
        descriptor.fetchLimit = 1
        return try modelContext.fetchHistory(descriptor).first?.token
    }
}
