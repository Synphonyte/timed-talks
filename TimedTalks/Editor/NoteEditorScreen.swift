import SwiftUI

/// A plain text editor. Replaced by the Markdown editor in M2.
struct NoteEditorScreen: View {
    let store: NotesStore
    let noteID: Note.ID

    @FocusState private var isFocused: Bool

    var body: some View {
        TextEditor(text: Binding { @MainActor in
            store.note(id: noteID)?.markdown ?? ""
        } set: { @MainActor text in
            store.replaceText(of: noteID, with: text)
        })
        .font(.body)
        .focused($isFocused)
        .navigationTitle(store.note(id: noteID)?.title ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear { isFocused = store.newNoteID == noteID }
        .onDisappear { Task { await store.flush() } }
    }
}
