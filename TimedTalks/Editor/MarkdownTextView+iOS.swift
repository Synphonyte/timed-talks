#if os(iOS)
import SwiftUI
import UIKit

/// Edits the Markdown source of one note. Give it a new identity to show another note.
struct MarkdownTextView: UIViewRepresentable {
    let coordinator: EditorCoordinator
    /// Whether the keyboard opens at once.
    let startsFocused: Bool

    func makeCoordinator() -> EditorCoordinator { coordinator }

    func makeUIView(context: Context) -> EditorTextView {
        let textView = Self.makeTextView(coordinator: context.coordinator)
        textView.startsFocused = startsFocused
        return textView
    }

    static func makeTextView(coordinator: EditorCoordinator) -> EditorTextView {
        let textView = EditorTextView(usingTextLayoutManager: true)
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(
            top: 12, left: EditorGutter.textStart - textView.textContainer.lineFragmentPadding,
            bottom: 24, right: 12)
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        textView.isFindInteractionEnabled = true
        textView.allowedWritingToolsResultOptions = .plainText
        textView.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (textView: EditorTextView, _: UITraitCollection) in
            textView.coordinator?.textSizeDidChange()
        }
        coordinator.attach(textView)
        textView.delegate = coordinator
        return textView
    }

    /// The text belongs to the text view while it is edited, so nothing is ever assigned here.
    func updateUIView(_ textView: EditorTextView, context: Context) {}
}

final class EditorTextView: UITextView {
    weak var coordinator: EditorCoordinator?
    var startsFocused = false

    private var visibleFragments: [NSTextLayoutFragment] = []
    private var lastHeight: CGFloat = 0

    // MARK: - For the coordinator

    var storage: NSTextStorage { textStorage }
    var isComposing: Bool { markedTextRange != nil }
    var containerTop: CGFloat { textContainerInset.top }

    var selection: NSRange {
        get { selectedRange }
        set { if newValue != selectedRange { selectedRange = newValue } }
    }

    /// Like typing, so that it can be undone.
    func replaceAsUser(_ range: NSRange, with text: String) {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length),
              let textRange = textRange(from: start, to: end) else { return }
        replace(textRange, withText: text)
    }

    /// The top and bottom of the caret in content space.
    var caretRow: ClosedRange<CGFloat>? {
        guard let caret = selectedTextRange?.end else { return nil }
        let rect = caretRect(for: caret)
        guard !rect.isNull, !rect.isInfinite, rect.height > 0 else { return nil }
        return rect.minY...rect.maxY
    }

    /// The point in content space that is shown in the top left corner of the view.
    var visibleOrigin: CGPoint { contentOffset }

    func focus() { _ = becomeFirstResponder() }

    /// UIKit does this by itself when the focus moves to the popover.
    func endTypingStep() {}

    // MARK: - Gutter

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        coordinator?.focusDidChange(to: isFirstResponder)
        return result
    }

    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        coordinator?.focusDidChange(to: isFirstResponder)
        return result
    }

    /// A tap on a gutter item must not move the caret and open the keyboard as well. Scrolling can
    /// begin anywhere.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer.view === self, !(gestureRecognizer is UIPanGestureRecognizer),
           coordinator?.isInGutterItem(gestureRecognizer.location(in: self)) == true { return false }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    /// VoiceOver does not look inside of a text view, so the gutter items are offered as actions.
    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            let items = coordinator?.gutterItems ?? []
            return (super.accessibilityCustomActions ?? []) + items.map { item in
                UIAccessibilityCustomAction(name: item.accessibilityLabel) { [weak self] _ in
                    self?.coordinator?.editTimestamp(of: item.id)
                    return true
                }
            }
        }
        set { super.accessibilityCustomActions = newValue }
    }

    // MARK: - Layout

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, startsFocused else { return }
        startsFocused = !becomeFirstResponder()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // SwiftUI makes the view smaller when the keyboard appears.
        // `scrollRectToVisible` does nothing while the view lays out, so set the offset directly.
        let shrunk = bounds.height < lastHeight
        lastHeight = bounds.height
        // The popover for the timestamp opens the keyboard as well, and belongs to the line of the caret.
        guard shrunk, isFirstResponder || coordinator?.isEditingTimestamp == true, let caret = selectedTextRange?.end else { return }
        let caretRect = caretRect(for: caret).insetBy(dx: 0, dy: -8)
        let visibleTop = contentOffset.y + adjustedContentInset.top
        let visibleBottom = contentOffset.y + bounds.height
        let maxOffset = max(
            -adjustedContentInset.top, contentSize.height + adjustedContentInset.bottom - bounds.height)
        let y: CGFloat
        if caretRect.minY < visibleTop {
            y = max(-adjustedContentInset.top, caretRect.minY - adjustedContentInset.top)
        } else if caretRect.maxY > visibleBottom {
            y = min(maxOffset, caretRect.maxY - bounds.height)
        } else {
            return
        }
        setContentOffset(CGPoint(x: contentOffset.x, y: y), animated: false)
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

extension EditorCoordinator: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) { textDidChange() }
    func textViewDidChangeSelection(_ textView: UITextView) { selectionDidChange() }
    func textViewWritingToolsDidEnd(_ textView: UITextView) { writingToolsDidEnd() }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { textDidScroll() }
}
#endif
