#if os(macOS)
import AppKit
import SwiftUI

/// Edits the Markdown source of one note. Give it a new identity to show another note.
struct MarkdownTextView: NSViewRepresentable {
    let model: NoteEditorModel
    /// Whether the note can be typed into at once.
    let startsFocused: Bool

    func makeCoordinator() -> EditorCoordinator { EditorCoordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let (scrollView, textView) = Self.makeScrollView(coordinator: context.coordinator)
        textView.startsFocused = startsFocused
        return scrollView
    }

    static func makeScrollView(coordinator: EditorCoordinator) -> (NSScrollView, EditorTextView) {
        let textView = EditorTextView(usingTextLayoutManager: true)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = .width
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 12, height: 12)
        // Pasted text loses its formatting. The Markdown styling is not affected.
        textView.isRichText = false
        textView.usesFontPanel = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.allowedWritingToolsResultOptions = .plainText
        coordinator.attach(textView)
        textView.delegate = coordinator

        let scrollView = EditorScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.documentView = textView
        return (scrollView, textView)
    }

    /// The text belongs to the text view while it is edited, so nothing is ever assigned here.
    func updateNSView(_ scrollView: NSScrollView, context: Context) {}
}

/// Keeps the text view at least as high as the visible area, so that a click below a short text
/// still reaches it.
private final class EditorScrollView: NSScrollView {
    private var lastHeight: CGFloat = 0

    override func tile() {
        super.tile()
        guard contentSize.height != lastHeight, let textView = documentView as? EditorTextView else { return }
        // Only then can the height depend on the visible area and not on the text.
        let wasFilling = textView.frame.height <= lastHeight
        lastHeight = contentSize.height
        textView.minSize = NSSize(width: 0, height: lastHeight)
        if wasFilling { textView.sizeToFit() }
        textView.setFrameSize(textView.frame.size)
    }
}

final class EditorTextView: NSTextView {
    weak var coordinator: EditorCoordinator?
    var startsFocused = false

    private var visibleFragments: [NSTextLayoutFragment] = []
    /// Used instead of the window's, which would keep the steps of a note that was closed.
    fileprivate let ownUndoManager = UndoManager()

    // MARK: - For the coordinator

    /// Only a text view without a text system has none.
    var storage: NSTextStorage { textStorage! }
    var isComposing: Bool { hasMarkedText() }
    var containerTop: CGFloat { textContainerOrigin.y }

    var selection: NSRange {
        get { selectedRange() }
        set { if newValue != selectedRange() { setSelectedRange(newValue) } }
    }

    /// Like typing, so that it can be undone.
    func replaceAsUser(_ range: NSRange, with text: String) {
        insertText(text, replacementRange: range)
    }

    // MARK: - Layout

    /// The text view does not always keep to its minimum size by itself.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(NSSize(width: newSize.width, height: max(newSize.height, minSize.height)))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, startsFocused else { return }
        startsFocused = false
        // SwiftUI sets the focus itself while it adds the view.
        Task { window?.makeFirstResponder(self) }
    }

    override func textViewportLayoutControllerWillLayout(
        _ textViewportLayoutController: NSTextViewportLayoutController
    ) {
        super.textViewportLayoutControllerWillLayout(textViewportLayoutController)
        visibleFragments = []
    }

    override func textViewportLayoutController(
        _ textViewportLayoutController: NSTextViewportLayoutController,
        configureRenderingSurfaceFor textLayoutFragment: NSTextLayoutFragment
    ) {
        super.textViewportLayoutController(
            textViewportLayoutController, configureRenderingSurfaceFor: textLayoutFragment)
        visibleFragments.append(textLayoutFragment)
    }

    override func textViewportLayoutControllerDidLayout(
        _ textViewportLayoutController: NSTextViewportLayoutController
    ) {
        super.textViewportLayoutControllerDidLayout(textViewportLayoutController)
        coordinator?.viewportDidLayout(visibleFragments)
    }
}

extension EditorCoordinator: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) { textDidChange() }
    func textViewDidChangeSelection(_ notification: Notification) { selectionDidChange() }
    func textViewWritingToolsDidEnd(_ textView: NSTextView) { writingToolsDidEnd() }
    func undoManager(for view: NSTextView) -> UndoManager? { (view as? EditorTextView)?.ownUndoManager }
}
#endif
