#if os(iOS)
import UIKit

/// Calls back once per frame until it is stopped.
@MainActor
final class DisplayLink: NSObject {
    private let onFrame: (TimeInterval) -> Void
    private var link: CADisplayLink?

    init(onFrame: @escaping (TimeInterval) -> Void) {
        self.onFrame = onFrame
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        self.link = link
        setFast(false)
    }

    /// The full frame rate is only needed while the text moves.
    func setFast(_ isFast: Bool) {
        link?.preferredFrameRateRange = isFast
            ? CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            : CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func frame(_ link: CADisplayLink) {
        onFrame(link.targetTimestamp)
    }
}
#endif
