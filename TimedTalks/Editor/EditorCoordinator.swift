#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Connects the text view with the note: passes every edit on to the model, replaces line breaks
/// that the app does not use, styles the Markdown, and shows the timestamps next to the lines.
///
/// Works the same on all platforms; `EditorTextView` hides the differences.
@MainActor
final class EditorCoordinator: NSObject {
    /// The rows on the screen, in content space.
    private(set) var visibleRows = RowLayout(rows: [])

    private let model: NoteEditorModel
    private weak var textView: EditorTextView?
    private lazy var styler = MarkdownStyler.editor()
    private let gutter = EditorGutter()
    private var hasFocus = false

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
        updateGutter()
    }

    func focusDidChange(to hasFocus: Bool) {
        self.hasFocus = hasFocus
        updateGutter()
    }

    func textDidScroll() { updatePopoverAnchor() }

    func writingToolsDidEnd() { finishEdit(isWritingToolsActive: false) }

    func textSizeDidChange() {
        guard let textView else { return }
        styler = .editor()
        unstyledRange.add(editedRange: NSRange(location: 0, length: textView.storage.length), changeInLength: 0)
        finishEdit()
    }

    func viewportDidLayout(_ fragments: [NSTextLayoutFragment]) {
        guard let textView, let manager = textView.textLayoutManager else { return }
        let lineStarts = currentLineStarts(in: textView)
        visibleRows = RowLayout(rows: fragments.flatMap {
            LineGeometry.rows(
                of: $0, manager: manager, containerTop: textView.containerTop, lineStarts: lineStarts)
        })
        updateGutter()
    }

    private func currentLineStarts(in textView: EditorTextView) -> [Int] {
        let starts = lineStarts ?? LineGeometry.lineStarts(of: textView.storage.string)
        lineStarts = starts
        return starts
    }

    // MARK: - Gutter

    var gutterItems: [GutterItem] { gutter.items }

    func isInGutterItem(_ point: CGPoint) -> Bool { gutter.contains(point) }

    /// Whether the popover is open.
    var isEditingTimestamp: Bool { model.editedLine != nil }

    /// The line of the caret. While the popover is open the text view has no focus, but the line keeps it.
    private func focusedLine(in textView: EditorTextView) -> Int? {
        if let editedLine = model.editedLine { return editedLine.draft.lineIndex }
        return hasFocus ? caretLine(in: textView) : nil
    }

    private func caretLine(in textView: EditorTextView) -> Int {
        let selection = textView.selection
        let caret = selection.location + selection.length
        let starts = currentLineStarts(in: textView)
        return (starts.firstIndex { $0 > caret } ?? starts.count) - 1
    }

    private func updateGutter() {
        guard let textView else { return }
        let lines = model.lines
        let focusedLine = focusedLine(in: textView)
        var rows = visibleRows.rows
        // TextKit may report no row for a blank last line, and has none for a text without characters.
        if let focusedLine, focusedLine == lines.count - 1, lines[focusedLine].text.isEmpty,
           rows.isEmpty ? focusedLine == 0 : rows.last?.lineIndex == focusedLine - 1,
           let caret = textView.caretRow {
            let end = textView.storage.length
            rows.append(VisualRow(
                lineIndex: focusedLine, characters: end..<end, minY: caret.lowerBound, maxY: caret.upperBound))
        }
        let items = GutterItem.items(
            rows: rows, lines: lines, conflicts: model.conflicts, focusedLine: focusedLine)
        gutter.show(items, in: textView) { [weak self] in self?.editTimestamp(of: $0) }
        updatePopoverAnchor()
    }

    private func updatePopoverAnchor() {
        guard let id = model.editedLine?.id, let textView,
              let item = gutter.items.first(where: { $0.id == id }) else { return }
        let origin = textView.visibleOrigin
        let anchor = EditorGutter.frame(of: item).offsetBy(dx: -origin.x, dy: -origin.y)
        if anchor != model.popoverAnchor { model.popoverAnchor = anchor }
    }

    // MARK: - Timestamps

    /// Opens the popover.
    func editTimestamp(of lineID: NoteLine.ID) {
        guard let textView, model.editedLine == nil else { return }
        if textView.isComposing { textView.unmarkText() }
        guard let line = model.editedLine(id: lineID) else { return }
        if caretLine(in: textView) != line.draft.lineIndex {
            let start = currentLineStarts(in: textView)[line.draft.lineIndex]
            let length = model.lines[line.draft.lineIndex].text.utf16.count
            textView.selection = NSRange(location: start + length, length: 0)
        }
        model.editedLine = line
        updateGutter()
    }

    /// Closes the popover and continues with the text.
    func finishTimestamp(of lineID: NoteLine.ID, _ result: TimestampPopover.Result) {
        // Closing reports a second time that it is closed.
        guard model.editedLine?.id == lineID else { return }
        model.editedLine = nil
        switch result {
        case .save(let timestamp): setTimestamp(timestamp, of: lineID)
        case .remove: setTimestamp(nil, of: lineID)
        case .cancel: break
        }
        textView?.focus()
        updateGutter()
    }

    private func setTimestamp(_ timestamp: TalkTimestamp?, of lineID: NoteLine.ID) {
        guard let change = model.setTimestamp(timestamp, of: lineID) else { return }
        textView?.endTypingStep()
        registerUndo(of: change, origin: .undo)
    }

    /// In the same undo manager as the edits of the text, so that everything is undone in order.
    private func registerUndo(of change: LineIdentityReconciler.TimestampChange, origin: LineIdentityReconciler.Origin) {
        guard let undoManager = textView?.undoManager else { return }
        undoManager.registerUndo(withTarget: self) { coordinator in
            coordinator.model.revert(change, origin: origin)
            // While undoing this is registered to redo, and the other way around.
            coordinator.registerUndo(of: change, origin: origin == .undo ? .redo : .undo)
            coordinator.updateGutter()
        }
        undoManager.setActionName(
            change.before == nil ? "Add Timestamp" : change.after == nil ? "Remove Timestamp" : "Change Timestamp")
    }

    // MARK: - Presenting

    enum PresentationCheck: Equatable {
        case ready(Note)
        /// The number of timestamps that have to be corrected first.
        case conflicts(Int)
    }

    /// Completes what is still being composed and checks whether the note can be presented.
    func checkForPresenting() -> PresentationCheck? {
        if let textView, textView.isComposing {
            textView.unmarkText()
            finishEdit()
        }
        guard let note = model.note else { return nil }
        return model.conflicts.isEmpty ? .ready(note) : .conflicts(model.conflicts.reasons.count)
    }

    /// Moves the caret to the first line whose timestamp is wrong.
    func showFirstConflict() {
        guard let textView, let line = model.conflicts.reasons.keys.min() else { return }
        let end = currentLineStarts(in: textView)[line] + model.lines[line].text.utf16.count
        textView.focus()
        textView.selection = NSRange(location: end, length: 0)
        textView.scrollRangeToVisible(textView.selection)
        updateGutter()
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
