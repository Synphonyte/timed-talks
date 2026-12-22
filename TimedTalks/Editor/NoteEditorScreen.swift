import SwiftUI

struct NoteEditorScreen: View {
    let store: NotesStore
    let noteID: Note.ID
    /// Opens the presenter. Without it there is no button for it.
    let present: ((Note) -> Void)?

    @State private var model: NoteEditorModel
    @State private var coordinator: EditorCoordinator
    /// The alert that explains why the note cannot be presented.
    @State private var isShowingConflicts = false
    @State private var conflictCount = 0

    init(store: NotesStore, noteID: Note.ID, present: ((Note) -> Void)?) {
        self.store = store
        self.noteID = noteID
        self.present = present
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
            .toolbar {
                if let present {
                    ToolbarItem(placement: .primaryAction) {
                        // Stays enabled when there are conflicts, so that the reason can be shown.
                        Button("Present", systemImage: "play.rectangle") { startPresenting(present) }
                            .disabled(store.note(id: noteID)?.isBlank != false)
                    }
                }
            }
            .alert(
                conflictCount == 1 ? "1 timestamp needs correcting" : "\(conflictCount) timestamps need correcting",
                isPresented: $isShowingConflicts
            ) {
                Button("Show") { coordinator.showFirstConflict() }
                    .keyboardShortcut(.defaultAction)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Timestamps must increase from top to bottom before the talk can be presented.")
            }
            .onDisappear { Task { await store.flush() } }
    }

    private func startPresenting(_ present: (Note) -> Void) {
        coordinator.endEditing()
        guard let note = store.note(id: noteID) else { return }
        if model.conflicts.isEmpty {
            present(note)
        } else {
            conflictCount = model.conflicts.reasons.count
            isShowingConflicts = true
        }
    }

    /// Set to `nil` when the user closes the popover without a button.
    private var editedLine: Binding<NoteEditorModel.EditedLine?> {
        Binding { @MainActor in model.editedLine } set: { @MainActor line in
            if line == nil, let id = model.editedLine?.id { coordinator.finishTimestamp(of: id, .cancel) }
        }
    }
}
