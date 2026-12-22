import Foundation

/// The values that are tuned on real devices in M0.
struct ScrollStepperConfiguration: Equatable, Sendable {
    /// Seconds a step takes.
    var stepDuration: TimeInterval = 0.8
    /// Seconds after a manual scroll in which no step starts.
    var gracePeriod: TimeInterval = 2
    /// Where a step puts the current row, as a fraction of the viewport height from the top.
    var upperMark: CGFloat = 1.0 / 3
    /// Where the current row triggers a step, as a fraction of the viewport height from the top.
    var lowerMark: CGFloat = 2.0 / 3
}

struct Viewport: Equatable, Sendable {
    /// Usable height, without top bar and safe areas.
    var height: CGFloat
    /// Height of the text, without the empty space added below it.
    var contentHeight: CGFloat
}

/// Decides when the text moves on, and how. Times are seconds of any clock that runs in real time,
/// independent of the talk's clock, which can be paused.
struct ScrollStepper: Equatable, Sendable {
    struct Step: Equatable, Sendable {
        var start: TimeInterval
        var duration: TimeInterval
        var from: CGFloat
        var to: CGFloat

        func offset(at time: TimeInterval) -> CGFloat {
            guard duration > 0 else { return to }
            let progress = min(max((time - start) / duration, 0), 1)
            let eased = progress * progress * (3 - 2 * progress)
            return from + CGFloat(eased) * (to - from)
        }

        func isFinished(at time: TimeInterval) -> Bool { time - start >= duration }
    }

    var configuration = ScrollStepperConfiguration()
    private(set) var step: Step?
    private var lastManualScroll: TimeInterval?

    init(configuration: ScrollStepperConfiguration = .init()) {
        self.configuration = configuration
    }

    /// Empty space needed below the text so that even the last row can reach the upper mark.
    func spaceBelowText(viewportHeight: CGFloat) -> CGFloat {
        viewportHeight * (1 - configuration.upperMark)
    }

    func maximumOffset(in viewport: Viewport) -> CGFloat {
        max(0, viewport.contentHeight - viewport.height * configuration.upperMark)
    }

    /// The offset that puts `center` at the upper mark, or as close to it as the text allows.
    func targetOffset(forRowAt center: CGFloat, in viewport: Viewport) -> CGFloat {
        min(max(center - viewport.height * configuration.upperMark, 0), maximumOffset(in: viewport))
    }

    func isPastLowerMark(_ center: CGFloat, offset: CGFloat, in viewport: Viewport) -> Bool {
        center - offset >= viewport.height * configuration.lowerMark
    }

    /// The offset when the presenter opens.
    func initialOffset(forRowAt center: CGFloat, in viewport: Viewport) -> CGFloat {
        isPastLowerMark(center, offset: 0, in: viewport) ? targetOffset(forRowAt: center, in: viewport) : 0
    }

    /// The offset to show now, or `nil` if the text stands still.
    ///
    /// - Parameter canStart: Whether a new step may start. A moving step is always finished.
    mutating func nextOffset(
        at time: TimeInterval, offset: CGFloat, currentRowCenter center: CGFloat, in viewport: Viewport,
        canStart: Bool
    ) -> CGFloat? {
        if step == nil {
            guard canStart, !isInGracePeriod(at: time),
                  isPastLowerMark(center, offset: offset, in: viewport)
            else { return nil }
            let target = targetOffset(forRowAt: center, in: viewport)
            guard target > offset else { return nil }
            step = Step(start: time, duration: configuration.stepDuration, from: offset, to: target)
        }
        guard let step else { return nil }
        if step.isFinished(at: time) { self.step = nil }
        return step.offset(at: time)
    }

    mutating func cancelStep() {
        step = nil
    }

    mutating func manualScrollEnded(at time: TimeInterval) {
        lastManualScroll = time
    }

    private func isInGracePeriod(at time: TimeInterval) -> Bool {
        guard let lastManualScroll else { return false }
        return time - lastManualScroll < configuration.gracePeriod
    }
}
