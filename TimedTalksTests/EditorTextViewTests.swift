#if os(iOS) || os(macOS)
import Foundation
import Testing
@testable import TimedTalks
#if os(macOS)
import AppKit
private typealias PlatformWindow = NSWindow
#else
import UIKit
private typealias PlatformWindow = UIWindow
#endif

/// Edits a real text view, as the user does.
@MainActor
struct EditorTextViewTests {
    private let note = Note(lines: [
        NoteLine(text: "# Intro", timestamp: TalkTimestamp(minutes: 1)),
        NoteLine(text: "Hello"),
        NoteLine(text: "Bye", timestamp: TalkTimestamp(minutes: 5)),
    ])

    private func makeEditor(startsFocused: Bool = false) async -> Editor {
        let store = NotesStore(saveDelay: .seconds(3600)) { [note] in SingleNoteRepository(note: note) }
        await store.load()
        return Editor(store: store, noteID: note.id, startsFocused: startsFocused)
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

    /// Pasting and the replacement of its line breaks are one step, for each kind of line break.
    @Test(arguments: ["a\r\nb", "a\u{2028}b", "a\u{2029}b", "a\rb", "a\u{85}b", "\r\n", "a\r\n\r\nb\u{2028}"])
    func undoRemovesAPasteWithItsLineBreaks(pasted: String) async throws {
        let editor = await makeEditor()
        let undoManager = try #require(editor.textView.undoManager)
        editor.replace(10..<10, with: pasted)
        let after = editor.note.lines
        #expect(after.map(\.text).joined(separator: "\n") == "# Intro\nHe" + pasted.sourceLines.joined(separator: "\n") + "llo\nBye")
        for _ in 0..<2 {
            undoManager.undo()
            #expect(editor.textView.storage.string == note.markdown)
            #expect(editor.note.lines == note.lines)
            undoManager.redo()
            #expect(editor.textView.storage.string == after.map(\.text).joined(separator: "\n"))
            #expect(editor.note.lines == after)
        }
    }

    @Test func typedTextLooksLikeItsLine() async {
        let editor = await makeEditor()
        editor.textView.selection = NSRange(location: 3, length: 0)
        editor.coordinator.selectionDidChange()
        #expect(editor.typingFontSize == editor.fontSize(at: 3))
        editor.textView.selection = NSRange(location: 10, length: 0)
        editor.coordinator.selectionDidChange()
        #expect(editor.typingFontSize == editor.fontSize(at: 10))
    }

    @Test func aNewNoteGetsTheFocus() async {
        let editor = await makeEditor(startsFocused: true)
        for _ in 0..<100 where !editor.isFocused { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(editor.isFocused)
    }

    #if os(iOS)
    /// As when the keyboard appears.
    @Test func theCaretStaysVisibleWhenTheViewGetsSmaller() async throws {
        let editor = await makeEditor(startsFocused: true)
        editor.replace(17..<17, with: String(repeating: "\nline", count: 100))
        editor.layOut()
        // In the last row on the screen.
        let textView = editor.textView
        let point = CGPoint(x: 100, y: textView.contentOffset.y + textView.bounds.height - 60)
        let position = try #require(textView.closestPosition(to: point))
        textView.selectedTextRange = textView.textRange(from: position, to: position)
        textView.frame.size.height = 300
        editor.layOut()
        let caret = textView.caretRect(for: position)
        #expect(caret.minY >= textView.contentOffset.y)
        #expect(caret.maxY <= textView.contentOffset.y + 300)
    }
    #else
    @Test func theTextFillsTheScrollView() async throws {
        let editor = await makeEditor()
        let scrollView = try #require(editor.textView.enclosingScrollView)
        for (width, height) in [(500.0, 400.0), (300, 400), (300, 250), (700, 600)] {
            scrollView.setFrameSize(NSSize(width: width, height: height))
            editor.layOut()
            // Not higher either, or a short note could be scrolled.
            #expect(editor.textView.frame.size == scrollView.contentSize)
            #expect(try #require(editor.textView.textContainer).size.width > width - 60)
        }
        editor.replace(17..<17, with: String(repeating: "\nline", count: 100))
        editor.layOut()
        #expect(editor.textView.frame.height > 1000)
        #expect(editor.textView.drawsBackground)
    }
    #endif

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
    let window: PlatformWindow

    init(store: NotesStore, noteID: Note.ID, startsFocused: Bool) {
        self.store = store
        self.noteID = noteID
        coordinator = EditorCoordinator(model: NoteEditorModel(store: store, noteID: noteID))
        let frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        #if os(macOS)
        let (scrollView, textView) = MarkdownTextView.makeScrollView(coordinator: coordinator)
        textView.startsFocused = startsFocused
        window = NSWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        scrollView.frame = frame
        window.contentView?.addSubview(scrollView)
        #else
        let textView = MarkdownTextView.makeTextView(coordinator: coordinator)
        textView.startsFocused = startsFocused
        textView.frame = frame
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        window.rootViewController?.view.addSubview(textView)
        #endif
        self.textView = textView
        layOut()
    }

    var note: Note { store.note(id: noteID)! }

    func replace(_ range: Range<Int>, with text: String) {
        textView.replaceAsUser(NSRange(range), with: text)
        // Changes made by code may not be reported to the delegate, unlike those of the user.
        coordinator.textDidChange()
    }

    func fontSize(at location: Int) -> CGFloat {
        (textView.storage.attribute(.font, at: location, effectiveRange: nil) as? PlatformFont)?.pointSize ?? 0
    }

    var typingFontSize: CGFloat { (textView.typingAttributes[.font] as? PlatformFont)?.pointSize ?? 0 }

    var isFocused: Bool {
        #if os(macOS)
        window.firstResponder === textView
        #else
        textView.isFirstResponder
        #endif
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
