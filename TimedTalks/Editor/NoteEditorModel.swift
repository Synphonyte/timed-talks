import Foundation
import Observation

/// Edits one note in the store while it is open in the editor.
@MainActor
@Observable
final class NoteEditorModel {
    /// The line whose timestamp is being edited in the popover. Set by the coordinator.
    var editedLine: EditedLine?
    /// Where the popover points to, relative to the visible area of the text view. It stays when the
    /// popover closes, so that it does not jump away.
    var popoverAnchor = CGRect.zero

    struct EditedLine: Identifiable, Equatable {
        let id: NoteLine.ID
        let draft: TimestampDraft
    }

    @ObservationIgnored private(set) var conflicts: TimestampConflicts

    @ObservationIgnored private let store: NotesStore
    @ObservationIgnored private let noteID: Note.ID
    @ObservationIgnored private var reconciler = LineIdentityReconciler()

    init(store: NotesStore, noteID: Note.ID) {
        self.store = store
        self.noteID = noteID
        conflicts = TimestampConflicts(store.note(id: noteID)?.lines.map(\.timestamp) ?? [])
    }

    var note: Note? { store.note(id: noteID) }
    var text: String { store.note(id: noteID)?.markdown ?? "" }
    var lines: [NoteLine] { store.note(id: noteID)?.lines ?? [] }

    /// Must be called for every change of the text, in order. `text` is the text after the edit.
    func textDidChange(_ edit: TextEdit, to text: String, origin: LineIdentityReconciler.Origin) {
        updateLines { reconciler.update(&$0, with: edit, to: text, origin: origin) }
    }

    // MARK: - Timestamps

    /// Returns the change, to undo it later, or `nil` if there is none.
    func setTimestamp(
        _ timestamp: TalkTimestamp?, of lineID: NoteLine.ID
    ) -> LineIdentityReconciler.TimestampChange? {
        var change: LineIdentityReconciler.TimestampChange?
        updateLines { change = reconciler.setTimestamp(timestamp, of: lineID, in: &$0) }
        return change
    }

    /// Undoes or redoes a change.
    func revert(_ change: LineIdentityReconciler.TimestampChange, origin: LineIdentityReconciler.Origin) {
        updateLines { reconciler.revert(change, in: &$0, origin: origin) }
    }

    func editedLine(id: NoteLine.ID) -> EditedLine? {
        let lines = lines
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return nil }
        return EditedLine(id: id, draft: TimestampDraft(lineIndex: index, timestamps: lines.map(\.timestamp)))
    }

    private func updateLines(_ update: (inout [NoteLine]) -> Void) {
        store.edit(noteID) { note in
            let old = note.lines
            note.updateLines(update)
            // The conflicts also name lines, so they change if lines are added above.
            let hasTimestamps = !conflicts.isEmpty || note.lines.contains { $0.timestamp != nil }
            if hasTimestamps, !note.lines.elementsEqual(old, by: { $0.timestamp == $1.timestamp }) {
                conflicts = TimestampConflicts(note.lines.map(\.timestamp))
            }
        }
    }
}
