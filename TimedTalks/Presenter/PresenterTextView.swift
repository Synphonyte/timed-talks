#if os(iOS)
import UIKit

final class PresenterTextView: UITextView {
    weak var controller: PresenterController?
    private var visibleFragments: [NSTextLayoutFragment] = []

    override var contentSize: CGSize {
        didSet {
            if contentSize != oldValue { controller?.contentSizeDidChange(from: oldValue) }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        controller?.textViewDidLayOut()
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
        controller?.fragmentsDidAppear(visibleFragments)
    }
}
#endif
