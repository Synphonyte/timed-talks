import SwiftUI

struct RootView: View {
    let store: NotesStore

    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// A copy, so nothing that happens to the note can disturb a talk. It is presented from here and
    /// not from the editor, which may go away when the window changes its size.
    @State private var presentedNote: Note?
    #endif
    @State private var compactColumn = NavigationSplitViewColumn.sidebar

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            NotesListView(store: store)
                .navigationSplitViewColumnWidth(min: 220, ideal: 300)
        } detail: {
            NavigationStack { detail }
        }
        .task { await store.load() }
        .onChange(of: store.selection) { _, selection in
            compactColumn = selection == nil ? .sidebar : .detail
        }
        #if os(iOS)
        .onChange(of: compactColumn) { _, column in
            // Going back to the list on iPhone leaves the note.
            if column == .sidebar, horizontalSizeClass == .compact { store.select(nil) }
        }
        .fullScreenCover(item: $presentedNote) { PresenterScreen(note: $0) }
        #endif
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            #if os(macOS)
            Task { await store.flush() }
            #else
            store.flushInBackground()
            #endif
        }
        .alert(problemTitle, isPresented: hasProblem, presenting: store.problem) { _ in
            Button("OK") {}
        } message: { problem in
            switch problem {
            case .notSaved(let message): Text("Timed Talks will try again. \(message)")
            case .notDeleted(let message): Text(message)
            }
        }
    }

    /// Opens the presenter, which the Mac does not have.
    private var present: ((Note) -> Void)? {
        #if os(iOS)
        { presentedNote = $0 }
        #else
        nil
        #endif
    }

    private var hasProblem: Binding<Bool> {
        Binding { @MainActor in store.problem != nil } set: { @MainActor isShown in
            if !isShown { store.problem = nil }
        }
    }

    private var problemTitle: Text {
        if case .notDeleted = store.problem {
            Text("The note could not be deleted")
        } else {
            Text("A note could not be saved")
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let id = store.selection {
            if store.note(id: id) != nil {
                // A new editor for every note, so that undo and scroll position do not carry over.
                NoteEditorScreen(store: store, noteID: id, present: present).id(id)
            } else {
                ContentUnavailableView(
                    "Unreadable Note", systemImage: "exclamationmark.triangle",
                    description: Text(
                        "This note is damaged or was written by a newer version of Timed Talks. It is kept unchanged."))
            }
        } else {
            ContentUnavailableView("No Note Selected", systemImage: "note.text")
        }
    }
}
