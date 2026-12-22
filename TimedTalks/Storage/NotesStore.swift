import Foundation
import Observation

/// The notes in memory, which are the source of truth for the whole app, and their autosave.
@MainActor
@Observable
final class NotesStore {
    enum State: Equatable {
        case loading
        case loaded
        case failed(message: String)
    }

    enum Problem: Equatable {
        case notSaved(message: String)
        case notDeleted(message: String)
    }

    private(set) var state = State.loading
    /// The note changed last comes first.
    private(set) var notes: [StoredNote] = []
    private(set) var selection: Note.ID?
    /// Something that failed in the background and has not been shown yet.
    var problem: Problem?

    /// The note created last, as long as it stays selected. It is discarded if it is left blank.
    private(set) var newNoteID: Note.ID?

    @ObservationIgnored private let openRepository: @Sendable () async throws -> any NotesRepository
    @ObservationIgnored private var repository: (any NotesRepository)?
    @ObservationIgnored private let saveDelay: Duration

    /// Notes with changes that no write has picked up yet.
    @ObservationIgnored private var unsavedIDs: Set<Note.ID> = []
    /// Notes that are in the repository, or will be once all writes are done.
    @ObservationIgnored private var storedIDs: Set<Note.ID> = []
    @ObservationIgnored private var delayedSave: Task<Void, Never>?
    /// Each write waits for the one before, so an older version never overwrites a newer one.
    @ObservationIgnored private var lastWrite: Task<Void, Never>?

    init(
        saveDelay: Duration = .milliseconds(400),
        openRepository: @escaping @Sendable () async throws -> any NotesRepository
    ) {
        self.saveDelay = saveDelay
        self.openRepository = openRepository
    }

    // MARK: - Loading

    /// Can be called again after it failed. Does nothing once the notes are loaded.
    func load() async {
        guard state != .loaded else { return }
        state = .loading
        do {
            let repository = try await openRepository()
            let stored = try await repository.loadAll()
            guard state != .loaded else { return }
            self.repository = repository
            notes = stored
            storedIDs = Set(stored.map(\.id))
            sortNotes()
            state = .loaded
        } catch {
            guard state != .loaded else { return }
            state = .failed(message: error.localizedDescription)
        }
    }

    // MARK: - Notes

    func note(id: Note.ID) -> Note? {
        guard case .readable(let note) = notes.first(where: { $0.id == id }) else { return nil }
        return note
    }

    /// Leaving a note saves it, or discards it if it is new and still blank.
    func select(_ id: Note.ID?) {
        guard id != selection else { return }
        selection = id
        if let newNoteID {
            self.newNoteID = nil
            if note(id: newNoteID)?.isBlank == true { remove(newNoteID) }
        }
        saveNow()
    }

    /// Adds a blank note and selects it. It is not saved before its first edit.
    func createNote() {
        guard state == .loaded else { return }
        let note = Note()
        select(note.id)
        newNoteID = note.id
        notes.insert(.readable(note), at: 0)
    }

    func replaceText(of id: Note.ID, with text: String) {
        edit(id) { $0.replaceText(with: text) }
    }

    /// All changes of a note go through here.
    func edit(_ id: Note.ID, _ change: (inout Note) -> Void) {
        guard let old = note(id: id) else { return }
        var note = old
        change(&note)
        guard note.lines != old.lines else { return }
        note.modifiedAt = .now
        replace(note)
        unsavedIDs.insert(id)
        saveLater()
    }

    func delete(_ id: Note.ID) {
        if selection == id { selection = nil }
        if newNoteID == id { newNoteID = nil }
        remove(id)
    }

    private func replace(_ note: Note) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        notes[index] = .readable(note)
        if index > 0 { sortNotes() }
    }

    private func sortNotes() {
        notes.sort { $0.modifiedAt > $1.modifiedAt }
    }

    // MARK: - Saving

    /// Returns when everything up to now is written. Call it before the app may be stopped.
    func flush() async {
        saveNow()
        await lastWrite?.value
    }

    private func saveLater() {
        delayedSave?.cancel()
        delayedSave = Task { [saveDelay] in
            try? await Task.sleep(for: saveDelay)
            if !Task.isCancelled { saveNow() }
        }
    }

    private func saveNow() {
        delayedSave?.cancel()
        delayedSave = nil
        let ids = unsavedIDs
        unsavedIDs = []
        for id in ids {
            guard let note = note(id: id) else { continue }
            // The text was removed again before the first save.
            if note.isBlank, !storedIDs.contains(id) { continue }
            storedIDs.insert(id)
            write { [weak self] repository in
                do {
                    try await repository.save(note)
                } catch {
                    self?.saveFailed(id, error)
                }
            }
        }
    }

    private func saveFailed(_ id: Note.ID, _ error: any Error) {
        // Deleted in the meantime.
        guard note(id: id) != nil else { return }
        // Tried again with the next change, or when the note or the app is left.
        unsavedIDs.insert(id)
        problem = .notSaved(message: error.localizedDescription)
    }

    /// Also drops the pending save of the note, which would bring it back.
    private func remove(_ id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let removed = notes.remove(at: index)
        unsavedIDs.remove(id)
        guard storedIDs.remove(id) != nil else { return }
        write { [weak self] repository in
            do {
                try await repository.delete(id: id)
            } catch {
                self?.deleteFailed(removed, error)
            }
        }
    }

    private func deleteFailed(_ note: StoredNote, _ error: any Error) {
        notes.append(note)
        sortNotes()
        storedIDs.insert(note.id)
        if case .readable = note { unsavedIDs.insert(note.id) }
        problem = .notDeleted(message: error.localizedDescription)
    }

    private func write(_ operation: @escaping @MainActor (any NotesRepository) async -> Void) {
        guard let repository else { return }
        lastWrite = Task { [lastWrite] in
            await lastWrite?.value
            await operation(repository)
        }
    }
}
