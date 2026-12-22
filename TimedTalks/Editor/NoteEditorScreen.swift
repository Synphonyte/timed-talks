import SwiftUI

struct NoteEditorScreen: View {
    let store: NotesStore
    let noteID: Note.ID

    @State private var model: NoteEditorModel
    @State private var coordinator: EditorCoordinator

    init(store: NotesStore, noteID: Note.ID) {
        self.store = store
        self.noteID = noteID
        let model = NoteEditorModel(store: store, noteID: noteID)
        _model = State(initialValue: model)
        _coordinator = State(initialValue: EditorCoordinator(model: model))
    }

    var body: some View {
        MarkdownTextView(coordinator: coordinator, startsFocused: store.newNoteID == noteID)
            .popover(item: editedLine, attachmentAnchor: .rect(.rect(model.popoverAnchor))) { line in
                TimestampPopover(draft: line.draft) { coordinator.finishTimestamp(of: line.id, $0) }
                    // In landscape on iPhone the keyboard leaves no room for a popover.
                    .presentationCompactAdaptation(horizontal: .popover, vertical: .sheet)
            }
            #if os(iOS)
            // The text scrolls below the bars; the text view keeps the space for them free.
            .ignoresSafeArea(.container, edges: .vertical)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle(store.note(id: noteID)?.title ?? "")
            .onDisappear { Task { await store.flush() } }
    }

    /// Set to `nil` when the user closes the popover without a button.
    private var editedLine: Binding<NoteEditorModel.EditedLine?> {
        Binding { @MainActor in model.editedLine } set: { @MainActor line in
            if line == nil, let id = model.editedLine?.id { coordinator.finishTimestamp(of: id, .cancel) }
        }
    }
}
