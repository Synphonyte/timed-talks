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
            // A scroll bar that is always visible takes some of the width.
            let container = try #require(editor.textView.textContainer)
            #expect(editor.textView.textContainerOrigin.x + container.size.width == scrollView.contentSize.width - 12)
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

    // MARK: - Gutter and timestamps

    @Test func theTextStartsNextToTheGutter() async {
        let editor = await makeEditor()
        #expect(abs(editor.caretX(at: 0) - EditorGutter.textStart) < 1)
        #expect(abs(editor.caretX(at: 8) - EditorGutter.textStart) < 1)
        #expect(EditorGutter.textStart >= EditorGutter.width)
    }

    @Test func onlyTheFocusedLineOffersTheAddButton() async throws {
        let editor = await makeEditor()
        #expect(editor.coordinator.gutterItems.map(\.lineIndex) == [0, 2])
        editor.textView.focus()
        editor.select(9)
        #expect(editor.coordinator.gutterItems.map(\.lineIndex) == [0, 1, 2])
        #expect(editor.coordinator.gutterItems.map(\.isFocused) == [false, true, false])
        #expect(editor.coordinator.gutterItems[1].timestamp == nil)
        // The items are at their rows.
        for (item, row) in zip(editor.coordinator.gutterItems, editor.coordinator.visibleRows.rows) {
            #expect(item.center == row.center)
        }
        editor.select(15)
        #expect(editor.coordinator.gutterItems.map(\.lineIndex) == [0, 2])
        #expect(editor.gutterViews.count == 2)
    }

    @Test(arguments: ["", "\n", "Hello\n"])
    func aBlankLastLineOffersTheAddButton(text: String) async throws {
        let editor = await makeEditor()
        editor.replace(0..<17, with: "")
        editor.setTimestamps([0: nil])
        editor.replace(0..<0, with: text)
        editor.textView.focus()
        editor.select(text.utf16.count)
        editor.layOut()
        let item = try #require(editor.coordinator.gutterItems.first)
        #expect(editor.coordinator.gutterItems.count == 1)
        #expect(item.lineIndex == text.sourceLines.count - 1)
        #expect(item.timestamp == nil)
        #expect(item.center > editor.textView.containerTop)
        let rows = editor.coordinator.visibleRows.rows.filter { $0.lineIndex < item.lineIndex }
        #expect(rows.allSatisfy { $0.maxY <= item.center })
    }

    @Test func thePopoverChangesTheTimestamp() async throws {
        let editor = await makeEditor()
        let id = note.lines[1].id
        editor.textView.focus()
        editor.coordinator.editTimestamp(of: id)
        let edited = try #require(editor.model.editedLine)
        #expect(edited.draft.lineIndex == 1)
        #expect(edited.draft.text == "")
        // The caret moves to the line, which keeps the focus although the text view may lose it.
        #expect(editor.textView.selection == NSRange(location: 13, length: 0))
        editor.coordinator.focusDidChange(to: false)
        #expect(editor.coordinator.gutterItems.first(where: \.isFocused)?.lineIndex == 1)
        #expect(editor.model.popoverAnchor.height > 0)

        editor.coordinator.finishTimestamp(of: id, .save(TalkTimestamp(minutes: 3)))
        #expect(editor.model.editedLine == nil)
        #expect(editor.note.lines.map(\.timestamp?.minutes) == [1, 3, 5])
        #expect(editor.isFocused)
        #expect(editor.coordinator.gutterItems.map(\.timestamp?.minutes) == [1, 3, 5])

        editor.coordinator.editTimestamp(of: id)
        #expect(editor.model.editedLine?.draft.text == "3")
        editor.coordinator.finishTimestamp(of: id, .cancel)
        #expect(editor.note.lines.map(\.timestamp?.minutes) == [1, 3, 5])
        editor.coordinator.editTimestamp(of: id)
        editor.coordinator.finishTimestamp(of: id, .remove)
        #expect(editor.note.lines == note.lines)
    }

    @Test func thePopoverFollowsItsLineWhileScrolling() async throws {
        let editor = await makeEditor()
        editor.replace(17..<17, with: String(repeating: "\nline", count: 100))
        // On the Mac inserting text scrolls to its end.
        editor.scroll(to: 0)
        editor.layOut()
        editor.coordinator.editTimestamp(of: note.lines[2].id)
        let before = editor.model.popoverAnchor
        editor.scroll(to: 20)
        #expect(abs(editor.model.popoverAnchor.minY - (before.minY - 20)) < 0.5)
        editor.scroll(to: 0)
        #expect(abs(editor.model.popoverAnchor.minY - before.minY) < 0.5)
    }

    @Test func conflictsAreShownAndGoAway() async {
        let editor = await makeEditor()
        editor.setTimestamps([1: 1])
        #expect(editor.coordinator.gutterItems.map { $0.conflict != nil } == [false, true, false])
        #expect(editor.model.conflicts.reasons[1] == .notLater(thanLine: 0, TalkTimestamp(minutes: 1)))
        // Removing the first line corrects it.
        editor.replace(0..<8, with: "")
        #expect(editor.model.conflicts.isEmpty)
        #expect(editor.note.lines.map(\.timestamp?.minutes) == [1, 5])
    }

    @Test func onlyANoteWithoutConflictsCanBePresented() async {
        let editor = await makeEditor()
        #expect(editor.coordinator.checkForPresenting() == .ready(editor.note))
        editor.setTimestamps([1: 7])
        #expect(editor.coordinator.checkForPresenting() == .conflicts(1))
        editor.setTimestamps([1: 3])
        #expect(editor.coordinator.checkForPresenting() == .ready(editor.note))
        #expect(editor.note.lines.map(\.timestamp?.minutes) == [1, 3, 5])
    }

    /// The "Show" button of the alert that refuses to present.
    @Test func theFirstConflictIsShown() async throws {
        let editor = await makeEditor()
        editor.replace(17..<17, with: String(repeating: "\nline", count: 100))
        editor.setTimestamps([60: 9, 70: 3, 80: 4])
        #expect(editor.model.conflicts.reasons.keys.sorted() == [70, 80])
        editor.scroll(to: 0)
        editor.layOut()
        editor.coordinator.showFirstConflict()
        editor.layOut()
        // UIKit scrolls there with an animation.
        for _ in 0..<100 where !editor.coordinator.visibleRows.rows.contains(where: { $0.lineIndex == 70 }) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(editor.isFocused)
        #expect(editor.textView.selection == NSRange(location: 17 + 68 * 5, length: 0))
        #expect(editor.coordinator.gutterItems.first(where: \.isFocused)?.lineIndex == 70)
        #expect(editor.coordinator.visibleRows.rows.contains { $0.lineIndex == 70 })
    }

    /// Text edits and timestamps mixed, each in an event of its own as when the user does it.
    @Test func timestampsAreUndoneInOrderWithTheText() async throws {
        let editor = await makeEditor()
        let undoManager = try #require(editor.textView.undoManager)
        undoManager.groupsByEvent = false
        func step(_ change: () -> Void) {
            undoManager.beginUndoGrouping()
            change()
            undoManager.endUndoGrouping()
        }
        var states = [editor.note.lines]
        step { editor.replace(13..<13, with: "!") }
        states.append(editor.note.lines)
        step { editor.setTimestamps([1: 3]) }
        states.append(editor.note.lines)
        #expect(undoManager.undoActionName == "Add Timestamp")
        step { editor.replace(14..<14, with: "?") }
        states.append(editor.note.lines)
        step { editor.setTimestamps([0: nil]) }
        states.append(editor.note.lines)
        step { editor.replace(0..<8, with: "") }
        states.append(editor.note.lines)

        for _ in 0..<2 {
            for state in states.reversed().dropFirst() {
                undoManager.undo()
                #expect(editor.note.lines == state)
                #expect(editor.textView.storage.string == state.map(\.text).joined(separator: "\n"))
            }
            #expect(!undoManager.canUndo)
            for state in states.dropFirst() {
                undoManager.redo()
                #expect(editor.note.lines == state)
            }
        }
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
    let model: NoteEditorModel
    let coordinator: EditorCoordinator
    let textView: EditorTextView
    let window: PlatformWindow

    init(store: NotesStore, noteID: Note.ID, startsFocused: Bool) {
        self.store = store
        self.noteID = noteID
        model = NoteEditorModel(store: store, noteID: noteID)
        coordinator = EditorCoordinator(model: model)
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

    /// Moves the caret.
    func select(_ location: Int) {
        textView.selection = NSRange(location: location, length: 0)
        coordinator.selectionDidChange()
    }

    /// The offset is relative to the first position.
    func scroll(to offset: CGFloat) {
        #if os(macOS)
        let clipView = textView.enclosingScrollView!.contentView
        clipView.scroll(to: NSPoint(x: 0, y: offset))
        #else
        textView.contentOffset.y = offset - textView.adjustedContentInset.top
        #endif
    }

    /// Minutes by line, through the popover.
    func setTimestamps(_ minutes: [Int: Int?]) {
        for (line, minutes) in minutes {
            let id = note.lines[line].id
            coordinator.editTimestamp(of: id)
            coordinator.finishTimestamp(of: id, minutes.map { .save(TalkTimestamp(minutes: $0)) } ?? .remove)
        }
    }

    /// Where text would be inserted. On iOS this is the middle of the caret.
    func caretX(at location: Int) -> CGFloat {
        #if os(macOS)
        let rect = textView.firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: nil)
        return textView.convert(window.convertFromScreen(rect), from: nil).minX
        #else
        return textView.caretRect(for: textView.position(from: textView.beginningOfDocument, offset: location)!).midX
        #endif
    }

    /// The views in the gutter.
    var gutterViews: [Any] {
        textView.subviews.filter { $0.frame.minX == 0 && $0.frame.width == EditorGutter.width }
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
