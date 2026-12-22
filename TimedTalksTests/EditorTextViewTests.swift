#if os(iOS) || os(macOS)
import Foundation
import Testing
@testable import TimedTalks
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Edits a real text view, as the user does.
@MainActor
struct EditorTextViewTests {
    private let note = Note(lines: [
        NoteLine(text: "# Intro", timestamp: TalkTimestamp(minutes: 1)),
        NoteLine(text: "Hello"),
        NoteLine(text: "Bye", timestamp: TalkTimestamp(minutes: 5)),
    ])

    private func makeEditor() async -> Editor {
        let store = NotesStore(saveDelay: .seconds(3600)) { [note] in SingleNoteRepository(note: note) }
        await store.load()
        return Editor(store: store, noteID: note.id)
    }

    @Test func theTextViewUsesTextKit2() async {
        let editor = await makeEditor()
        #expect(editor.textView.textLayoutManager != nil)
        #expect(editor.textView.storage.string == "# Intro\nHello\nBye")
    }

    @Test func editsReachTheNote() async {
        let editor = await makeEditor()
        editor.replace(13..<13, with: "\nNew")
        #expect(editor.note.lines.map(\.text) == ["# Intro", "Hello", "New", "Bye"])
        #expect(editor.note.lines.map(\.timestamp?.minutes) == [1, nil, nil, 5])
        #expect(editor.note.lines[3].id == note.lines[2].id)
    }

    @Test func otherLineBreaksAreReplaced() async {
        let editor = await makeEditor()
        editor.replace(10..<10, with: "a\r\nb\u{2028}c\r")
        #expect(editor.textView.storage.string == "# Intro\nHea\nb\nc\nllo\nBye")
        #expect(editor.note.lines.map(\.text) == ["# Intro", "Hea", "b", "c", "llo", "Bye"])
        #expect(editor.note.lines.map(\.timestamp?.minutes) == [1, nil, nil, nil, nil, 5])
    }

    @Test func headingsAreLargerAndRestyledWhileTyping() async {
        let editor = await makeEditor()
        #expect(editor.fontSize(at: 3) > editor.fontSize(at: 9))
        editor.replace(8..<8, with: "# ")
        #expect(editor.fontSize(at: 11) == editor.fontSize(at: 3))
        #expect(editor.textView.storage.string == "# Intro\n# Hello\nBye")
    }

    @Test func undoAndRedoKeepTimestamps() async throws {
        let editor = await makeEditor()
        let undoManager = try #require(editor.textView.undoManager)
        // Removes the last line, including its timestamp.
        editor.replace(13..<17, with: "")
        #expect(editor.note.lines.map(\.timestamp?.minutes) == [1, nil])
        #expect(undoManager.canUndo)
        undoManager.undo()
        #expect(editor.note.lines == note.lines)
        undoManager.redo()
        #expect(editor.note.lines.map(\.text) == ["# Intro", "Hello"])
    }

    @Test func rowsOnTheScreenAreReported() async throws {
        let editor = await makeEditor()
        editor.layOut()
        #expect(editor.coordinator.visibleRows.rows.map(\.lineIndex) == [0, 1, 2])
        #expect(try #require(editor.coordinator.visibleRows.rows.first).minY >= editor.textView.containerTop)
    }
}

@MainActor
private struct Editor {
    let store: NotesStore
    let noteID: Note.ID
    let coordinator: EditorCoordinator
    let textView: EditorTextView

    init(store: NotesStore, noteID: Note.ID) {
        self.store = store
        self.noteID = noteID
        coordinator = EditorCoordinator(model: NoteEditorModel(store: store, noteID: noteID))
        textView = EditorTextView(usingTextLayoutManager: true)
        textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        #if os(macOS)
        textView.allowsUndo = true
        #endif
        coordinator.attach(textView)
        textView.delegate = coordinator
    }

    var note: Note { store.note(id: noteID)! }

    func replace(_ range: Range<Int>, with text: String) {
        textView.replaceAsUser(NSRange(range), with: text)
        // Text views without a window may not report the end of an edit.
        coordinator.textDidChange()
    }

    func fontSize(at location: Int) -> CGFloat {
        (textView.storage.attribute(.font, at: location, effectiveRange: nil) as? PlatformFont)?.pointSize ?? 0
    }

    func layOut() {
        #if os(macOS)
        textView.layoutSubtreeIfNeeded()
        #else
        textView.layoutIfNeeded()
        #endif
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
    }
}

private struct SingleNoteRepository: NotesRepository {
    let note: Note

    func loadAll() -> [StoredNote] { [.readable(note)] }
    func save(_ note: Note) {}
    func delete(id: Note.ID) {}
    func externalChanges() -> AsyncStream<ExternalNoteChange> { AsyncStream { $0.finish() } }
}
#endif
