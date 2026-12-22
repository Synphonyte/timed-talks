#if os(iOS)
import UIKit

/// Shows the rendered note. Kept apart from the text view of the editor, with which it shares no
/// behaviour: this one only has to tell when its size changes.
final class PresenterTextView: UITextView {
    weak var controller: PresenterController?

    override func layoutSubviews() {
        super.layoutSubviews()
        controller?.textViewDidLayOut()
    }
}
#endif
