import Foundation

/// Edits one note in the store while it is open in the editor.
@MainActor
final class NoteEditorModel {
    private let store: NotesStore
    private let noteID: Note.ID
    private var reconciler = LineIdentityReconciler()

    init(store: NotesStore, noteID: Note.ID) {
        self.store = store
        self.noteID = noteID
    }

    var text: String { store.note(id: noteID)?.markdown ?? "" }

    /// Must be called for every change of the text, in order. `text` is the text after the edit.
    func textDidChange(_ edit: TextEdit, to text: String, origin: LineIdentityReconciler.Origin) {
        store.edit(noteID) { note in
            note.updateLines { reconciler.update(&$0, with: edit, to: text, origin: origin) }
        }
    }
}
