#if os(iOS)
import Observation
import UIKit

/// Connects the text view with the schedule: runs the clock, moves the text and notices when the
/// user scrolls.
@MainActor
@Observable
final class PresenterController: NSObject, UITextViewDelegate {
    private(set) var elapsedSeconds = 0
    private(set) var isRunning = false
    private(set) var shiftDisplay = ShiftDisplay.hidden
    /// Set as long as the note cannot be presented.
    private(set) var problem: String?

    @ObservationIgnored private let lines: [NoteLine]
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private let measure: Measure
    /// Where the source lines begin in the rendered text, whose markup is hidden.
    @ObservationIgnored private var lineStarts: [Int] = []
    @ObservationIgnored private var textSize: CGFloat = 0

    @ObservationIgnored private weak var textView: PresenterTextView?
    @ObservationIgnored private var displayLink: DisplayLink?
    @ObservationIgnored private var clock = TalkClock()
    @ObservationIgnored private var stepper = ScrollStepper() {
        didSet {
            let isMoving = stepper.step != nil
            if isMoving != (oldValue.step != nil) { displayLink?.setFast(isMoving) }
        }
    }
    @ObservationIgnored private var session: PresenterSession?
    @ObservationIgnored private var viewport = Viewport(height: 0, contentHeight: 0)

    /// The size of the text view for which `session` and `viewport` are valid.
    @ObservationIgnored private var laidOutSize = CGSize.zero
    @ObservationIgnored private var isLayingOut = false
    /// The offset that is accounted for; every other change was made by the user.
    @ObservationIgnored private var knownOffset: CGFloat = 0
    @ObservationIgnored private var isWritingOffset = false
    /// Top of the screen while the schedule is inactive, until the text is scrolled again.
    @ObservationIgnored private var inactivePlace: PlaceInText?

    @ObservationIgnored private var frameTime: TimeInterval = 0
    @ObservationIgnored private var lastManualChange: TimeInterval = 0
    /// Mouse wheel, scroll bar and keyboard do not report when they are done.
    @ObservationIgnored private var isScrollingWithoutTouch = false

    private static let quietPeriod: TimeInterval = 0.2

    /// Reads the row positions of a text view whose source lines begin at the given offsets.
    typealias Measure = @MainActor (UITextView, [Int]) -> LineGeometry.Measurement?

    /// - Parameters:
    ///   - now: Seconds of a monotonic clock.
    ///   - measure: Replaced in tests to have rows missing.
    init(
        note: Note, now: @escaping () -> TimeInterval = PresenterController.systemClock(),
        measure: @escaping Measure = { LineGeometry.measure($0, lineStarts: $1) }
    ) {
        lines = note.lines
        self.now = now
        self.measure = measure
        super.init()
    }

    nonisolated static func systemClock() -> () -> TimeInterval {
        let start = ContinuousClock.now
        return { start.duration(to: .now) / .seconds(1) }
    }

    // MARK: Lifecycle

    func attach(_ textView: PresenterTextView) {
        self.textView?.delegate = nil
        self.textView?.controller = nil
        // A new text view has to be laid out even if it has the same size as the previous one.
        laidOutSize = .zero
        textView.isEditable = false
        textView.isSelectable = false
        textView.scrollsToTop = false
        textView.alwaysBounceVertical = true
        textView.contentInsetAdjustmentBehavior = .never
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 20, bottom: 0, right: 20)
        textView.textContainer.lineFragmentPadding = 0
        textView.backgroundColor = .systemBackground
        textView.delegate = self
        textView.controller = self
        self.textView = textView
        if textSize > 0 { render() }
    }

    func startDisplayLink() {
        displayLink?.stop()
        displayLink = DisplayLink { [weak self] time in self?.tick(at: time) }
        displayLink?.setFast(stepper.step != nil)
    }

    /// Does nothing if another text view has already taken the place of this one.
    func detach(_ textView: PresenterTextView) {
        guard textView === self.textView else { return }
        displayLink?.stop()
        displayLink = nil
    }

    func toggleRunning() {
        if clock.isRunning { clock.pause(at: now()) } else { clock.start(at: now()) }
        isRunning = clock.isRunning
    }

    func setTextSize(_ size: CGFloat) {
        guard size != textSize else { return }
        textSize = size
        render()
    }

    // MARK: Layout

    private func render() {
        guard let textView else { return }
        isLayingOut = true
        let text = PresenterRenderer(size: textSize).render(lines)
        lineStarts = LineGeometry.lineStarts(of: text.string)
        textView.attributedText = text
        isLayingOut = false
        // Before the first layout pass there is no size yet; `textViewDidLayOut` takes over then.
        guard laidOutSize != .zero else { return }
        layOut()
        // Settle the text view now, so that nothing it still adjusts looks like a manual scroll.
        isLayingOut = true
        let offset = knownOffset
        textView.layoutIfNeeded()
        textView.contentOffset.y = offset
        knownOffset = textView.contentOffset.y
        isLayingOut = false
    }

    func textViewDidLayOut() {
        guard let textView, !isLayingOut, textSize > 0 else { return }
        let size = textView.bounds.size
        if size.width > 0, size.height > 0, size != laidOutSize { layOut() }
    }

    /// Reads all row positions and puts the text where it belongs in the new layout.
    private func layOut() {
        guard let textView else { return }
        isLayingOut = true
        defer { isLayingOut = false }
        guard let measurement = measure(textView, lineStarts) else {
            problem = "The text view is not using TextKit 2."
            return
        }
        let layout = measurement.layout
        let oldViewport = viewport
        laidOutSize = textView.bounds.size
        viewport = Viewport(height: laidOutSize.height, contentHeight: layout.contentHeight)
        textView.contentInset.bottom = stepper.spaceBelowText(viewportHeight: viewport.height)

        do {
            let offset = try place(layout, oldViewport: oldViewport)
            textView.contentOffset.y = offset
            knownOffset = textView.contentOffset.y
            problem = nil
        } catch {
            // The session still has the last layout that worked, and the next one continues from there.
            viewport = oldViewport
            problem = switch error {
            case .noText: "The note is empty."
            case .conflictingTimestamps: "Some timestamps are not in order."
            case .missingRow(let line): "Line \(line + 1) has a timestamp, but its position could not be determined."
            }
        }
    }

    /// Updates the session and returns the offset for the new layout.
    private func place(
        _ layout: RowLayout, oldViewport: Viewport
    ) throws(PresentationTimeline.BuildError) -> CGFloat {
        let elapsed = clock.elapsed(at: now())
        guard var session, let oldRow = session.currentRow(at: elapsed) else {
            let session = try PresenterSession(layout: layout, minutes: lines.map(\.timestamp?.minutes))
            self.session = session
            let center = session.currentRow(at: elapsed)?.center ?? 0
            return stepper.initialOffset(forRowAt: center, in: viewport)
        }
        let oldLayout = session.layout
        try session.relayout(layout)
        self.session = session

        guard session.isActive, let row = session.currentRow(at: elapsed) else {
            let place = inactivePlace ?? PlaceInText(layout: oldLayout, position: knownOffset)
            inactivePlace = place
            return min(max(place.position(in: layout), 0), stepper.maximumOffset(in: viewport))
        }
        if stepper.step != nil {
            stepper.cancelStep()
            return stepper.targetOffset(forRowAt: row.center, in: viewport)
        }
        var height = (oldRow.center - knownOffset) / oldViewport.height
        if knownOffset > 0 {
            height = min(max(height, stepper.configuration.upperMark), stepper.configuration.lowerMark)
        }
        return min(max(row.center - height * viewport.height, 0), stepper.maximumOffset(in: viewport))
    }

    // MARK: Frames

    func tick(at time: TimeInterval) {
        frameTime = time
        guard let textView, session != nil, problem == nil else { return }
        let elapsed = clock.elapsed(at: now())
        if Int(elapsed) != elapsedSeconds { elapsedSeconds = Int(elapsed) }
        if isTouching(textView) {
            isScrollingWithoutTouch = false
            beginInteraction()
            return
        }
        if session?.isInteracting == true {
            if isScrollingWithoutTouch, time - lastManualChange < Self.quietPeriod { return }
            isScrollingWithoutTouch = false
            session?.endInteraction(at: elapsed)
            if let display = session?.shiftDisplay, display != shiftDisplay { shiftDisplay = display }
            stepper.manualScrollEnded(at: time)
        }

        guard let session, let row = session.currentRow(at: elapsed) else { return }
        if let offset = stepper.nextOffset(
            at: time, offset: knownOffset, currentRowCenter: row.center, in: viewport,
            canStart: clock.isRunning && session.isActive
        ) {
            write(offset)
        }
    }

    private func write(_ offset: CGFloat) {
        guard let textView else { return }
        isWritingOffset = true
        textView.contentOffset.y = offset
        isWritingOffset = false
        knownOffset = textView.contentOffset.y
    }

    // MARK: Manual scrolling

    private func isTouching(_ scrollView: UIScrollView) -> Bool {
        scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
    }

    private func beginInteraction() {
        guard session?.isInteracting == false else { return }
        stepper.cancelStep()
        session?.beginInteraction(at: clock.elapsed(at: now()))
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // While the size changes, the text view moves the offset itself.
        guard problem == nil, !isLayingOut, !isWritingOffset, scrollView.bounds.size == laidOutSize else { return }
        let distance = scrollView.contentOffset.y - knownOffset
        guard distance != 0 else { return }
        knownOffset = scrollView.contentOffset.y
        beginInteraction()
        session?.scroll(by: distance)
        inactivePlace = nil
        lastManualChange = frameTime
        isScrollingWithoutTouch = !isTouching(scrollView)
    }

    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool { false }
}
#endif
