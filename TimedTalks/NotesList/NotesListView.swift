import SwiftUI

struct NotesListView: View {
    let store: NotesStore

    @State private var noteToDelete: StoredNote?

    var body: some View {
        List(selection: selection) {
            ForEach(store.notes) { note in
                NoteRowView(note: note)
                    .swipeActions {
                        // Without the destructive role, which would remove the row before the
                        // deletion is confirmed.
                        Button("Delete", systemImage: "trash") { noteToDelete = note }
                            .tint(.red)
                    }
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) { noteToDelete = note }
                    }
            }
        }
        #if os(macOS)
        .onDeleteCommand(perform: askToDeleteSelection)
        #else
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard store.selection != nil else { return .ignored }
            askToDeleteSelection()
            return .handled
        }
        #endif
        .overlay { placeholder }
        .navigationTitle("Notes")
        .toolbar {
            ToolbarItem { TestMenu() }
            ToolbarItem(placement: .primaryAction) {
                Button("New Note", systemImage: "square.and.pencil") { store.createNote() }
                    .keyboardShortcut("n")
                    .disabled(store.state != .loaded)
            }
        }
        .confirmationDialog(
            "Delete this note?",
            isPresented: isAskingToDelete,
            titleVisibility: .visible, presenting: noteToDelete
        ) { note in
            Button("Delete Note", role: .destructive) { store.delete(note.id) }
        } message: { note in
            switch note {
            case .readable(let note): Text("“\(note.title)” will be deleted. This cannot be undone.")
            case .unreadable: Text("A newer version of Timed Talks may be able to read it. This cannot be undone.")
            }
        }
    }

    private var selection: Binding<Note.ID?> {
        Binding { @MainActor in store.selection } set: { @MainActor id in store.select(id) }
    }

    private var isAskingToDelete: Binding<Bool> {
        Binding { @MainActor in noteToDelete != nil } set: { @MainActor isShown in
            if !isShown { noteToDelete = nil }
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        switch store.state {
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label("Notes Cannot Be Opened", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await store.load() } }
            }
        case .loaded where store.notes.isEmpty:
            ContentUnavailableView {
                Label("No Notes", systemImage: "note.text")
            } description: {
                Text("Create a note to write your first talk.")
            } actions: {
                Button("New Note") { store.createNote() }
            }
        case .loaded:
            EmptyView()
        }
    }

    private func askToDeleteSelection() {
        noteToDelete = store.notes.first { $0.id == store.selection }
    }
}
