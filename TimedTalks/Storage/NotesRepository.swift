import Foundation

/// Where notes are stored. Keeps the rest of the app independent of SwiftData.
protocol NotesRepository: Sendable {
    /// In no particular order.
    func loadAll() async throws -> [StoredNote]
    /// Updates the stored note with the same ID or adds a new one. Refuses to overwrite a note that
    /// cannot be read.
    func save(_ note: Note) async throws
    /// Does nothing if there is no such note.
    func delete(id: Note.ID) async throws
    /// Changes made by other devices from now on, or from the last `loadAll()` if there was one.
    /// The app's own changes are left out. Supports one listener at a time.
    func externalChanges() async throws -> AsyncStream<ExternalNoteChange>
}

/// Damaged, or written by a newer version of the app.
struct UnreadableNote: Identifiable, Hashable, Sendable {
    let id: UUID
    var modifiedAt: Date
}

enum StoredNote: Identifiable, Hashable, Sendable {
    case readable(Note)
    case unreadable(UnreadableNote)

    var id: UUID {
        switch self {
        case .readable(let note): note.id
        case .unreadable(let note): note.id
        }
    }

    var modifiedAt: Date {
        switch self {
        case .readable(let note): note.modifiedAt
        case .unreadable(let note): note.modifiedAt
        }
    }
}

enum ExternalNoteChange: Hashable, Sendable {
    /// Added or updated.
    case changed(StoredNote)
    case deleted(Note.ID)
}

enum NotesRepositoryError: Error {
    case unreadableNote
}
