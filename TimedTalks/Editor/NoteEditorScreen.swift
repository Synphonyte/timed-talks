import SwiftUI

struct NoteEditorScreen: View {
    let store: NotesStore
    let noteID: Note.ID

    @State private var model: NoteEditorModel

    init(store: NotesStore, noteID: Note.ID) {
        self.store = store
        self.noteID = noteID
        _model = State(initialValue: NoteEditorModel(store: store, noteID: noteID))
    }

    var body: some View {
        MarkdownTextView(model: model, startsFocused: store.newNoteID == noteID)
            #if os(iOS)
            // The text scrolls below the bars; the text view keeps the space for them free.
            .ignoresSafeArea(.container, edges: .vertical)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle(store.note(id: noteID)?.title ?? "")
            .onDisappear { Task { await store.flush() } }
    }
}
