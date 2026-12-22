#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Connects the text view with the note: passes every edit on to the model, replaces line breaks
/// that the app does not use, and styles the Markdown.
///
/// Works the same on all platforms; `EditorTextView` hides the differences.
@MainActor
final class EditorCoordinator: NSObject {
    /// The rows on the screen, in content space.
    private(set) var visibleRows = RowLayout(rows: [])

    private let model: NoteEditorModel
    private weak var textView: EditorTextView?
    private var styler = MarkdownStyler.editor()

    private var unstyledRange = PendingRange()
    /// May contain line breaks other than `\n`.
    private var uncheckedRange = PendingRange()
    private var lastOrigin = LineIdentityReconciler.Origin.edit
    private var isFinishing = false
    /// An edit was not finished because the system is still working on the text.
    private var hasUnfinishedEdit = false
    /// `nil` after an edit.
    private var lineStarts: [Int]?

    init(model: NoteEditorModel) {
        self.model = model
    }

    /// Shows the note in a new text view. After this the text is only changed by the user.
    func attach(_ textView: EditorTextView) {
        let text = NSMutableAttributedString(string: model.text)
        styler.style(text)
        textView.storage.setAttributedString(text)
        textView.storage.delegate = self
        textView.coordinator = self
        self.textView = textView
        updateTypingAttributes()
    }

    // MARK: - Events of the text view

    /// Called for every change of the characters, by the text storage. The characters must not be
    /// changed here.
    private func storageDidChange(in editedRange: NSRange, changeInLength delta: Int) {
        guard let textView else { return }
        let undoManager = textView.undoManager
        lastOrigin = undoManager?.isUndoing == true ? .undo : undoManager?.isRedoing == true ? .redo : .edit
        unstyledRange.add(editedRange: editedRange, changeInLength: delta)
        uncheckedRange.add(editedRange: editedRange, changeInLength: delta)
        lineStarts = nil

        let text = textView.storage.mutableString
        model.textDidChange(
            TextEdit(text: text, editedRange: editedRange, changeInLength: delta),
            to: text as String, origin: lastOrigin)
    }

    func textDidChange() { finishEdit() }

    func selectionDidChange() {
        guard !isFinishing else { return }
        // Composing text may end without another change of the text. If there is one, it was
        // finished by the time the task runs; it must not be interrupted here.
        if hasUnfinishedEdit {
            Task { if hasUnfinishedEdit { finishEdit() } }
        }
        updateTypingAttributes()
    }

    func writingToolsDidEnd() { finishEdit(isWritingToolsActive: false) }

    func textSizeDidChange() {
        guard let textView else { return }
        styler = .editor()
        unstyledRange.add(editedRange: NSRange(location: 0, length: textView.storage.length), changeInLength: 0)
        finishEdit()
    }

    func viewportDidLayout(_ fragments: [NSTextLayoutFragment]) {
        guard let textView, let manager = textView.textLayoutManager else { return }
        let lineStarts = lineStarts ?? LineGeometry.lineStarts(of: textView.storage.string)
        self.lineStarts = lineStarts
        visibleRows = RowLayout(rows: fragments.flatMap {
            LineGeometry.rows(
                of: $0, manager: manager, containerTop: textView.containerTop, lineStarts: lineStarts)
        })
    }

    // MARK: - After an edit

    /// Does what cannot be done while the text storage is changing, still in the same event.
    private func finishEdit(isWritingToolsActive: Bool? = nil) {
        guard !isFinishing, let textView else { return }
        // Changing the text now would disturb the system.
        hasUnfinishedEdit = textView.isComposing || isWritingToolsActive ?? textView.isWritingToolsActive
        guard !hasUnfinishedEdit else { return }

        isFinishing = true
        defer { isFinishing = false }
        // An edit now would destroy the steps left to redo, and undoing it would only bring it back.
        // Undo reverts an edit together with its replacements, so there is normally nothing to do.
        // Should it ever stop in between, the range stays unchecked and the next edit replaces them.
        if lastOrigin == .edit { normalizeLineBreaks(in: textView) }
        if let range = unstyledRange.take() {
            styler.style(textView.storage, edited: range)
        }
        updateTypingAttributes()
    }

    /// Belongs to the same event as the edit, so both are undone together.
    private func normalizeLineBreaks(in textView: EditorTextView) {
        guard let range = uncheckedRange.take() else { return }
        let replacements = LineBreaks.normalization(of: textView.storage.mutableString, in: range)
        guard !replacements.isEmpty else { return }
        let selection = LineBreaks.selection(textView.selection, after: replacements)
        for replacement in replacements {
            textView.replaceAsUser(replacement.range, with: replacement.text)
        }
        // These edits are known not to contain any.
        _ = uncheckedRange.take()
        textView.selection = selection
    }

    /// Text views derive these from the text before the caret, which may be a line of another kind.
    /// They determine the height of the caret in a blank line and the look of text being composed.
    private func updateTypingAttributes() {
        guard let textView, !textView.isComposing else { return }
        textView.typingAttributes = styler.typingAttributes(at: textView.selection.location, in: textView.storage)
    }
}

extension EditorCoordinator: NSTextStorageDelegate {
    #if os(macOS)
    typealias EditActions = NSTextStorageEditActions
    #else
    typealias EditActions = NSTextStorage.EditActions
    #endif

    /// Unlike the methods of the text view's delegate, this reports all changes with their exact
    /// range, also those of undo, dictation, autocorrection and Writing Tools.
    nonisolated func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: EditActions,
        range editedRange: NSRange, changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        // The text of a text view is only changed on the main thread.
        MainActor.assumeIsolated { storageDidChange(in: editedRange, changeInLength: delta) }
    }
}
