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
    /// Set if the note cannot be presented.
    private(set) var problem: String?

    // M0 only.
    private(set) var positionCheck: PositionCheck?
    private(set) var isCheckingPositions = false
    private(set) var readout = ""
    var showsReadout = false
    @ObservationIgnored var showsRowLines = false { didSet { updateRowLines() } }

    @ObservationIgnored private let note: SampleNote
    @ObservationIgnored private let now: () -> TimeInterval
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
    @ObservationIgnored private var framesSinceLayout = 0
    @ObservationIgnored private var lastManualChange: TimeInterval = 0
    /// Mouse wheel, scroll bar and keyboard do not report when they are done.
    @ObservationIgnored private var isScrollingWithoutTouch = false
    @ObservationIgnored private var offsetBeforeCheck: CGFloat = 0
    @ObservationIgnored private var lastReadout: TimeInterval = 0
    @ObservationIgnored private let rowLines = CAShapeLayer()

    private static let quietPeriod: TimeInterval = 0.2

    /// - Parameter now: Seconds of a monotonic clock.
    init(note: SampleNote, now: @escaping () -> TimeInterval = PresenterController.systemClock()) {
        self.note = note
        self.now = now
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
        rowLines.strokeColor = UIColor.systemOrange.cgColor
        rowLines.lineWidth = 0.5
        textView.layer.addSublayer(rowLines)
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

    func apply(_ configuration: ScrollStepperConfiguration, textSize: CGFloat) {
        stepper.configuration = configuration
        if textSize != self.textSize {
            self.textSize = textSize
            render()
        } else {
            updateSpaceBelowText()
        }
    }

    /// Adapts to changed marks. That can move the end of the scrolling range above the current
    /// offset, which must not look like a manual scroll.
    private func updateSpaceBelowText() {
        guard let textView, laidOutSize != .zero else { return }
        isWritingOffset = true
        textView.contentInset.bottom = stepper.spaceBelowText(viewportHeight: viewport.height)
        isWritingOffset = false
        write(min(textView.contentOffset.y, stepper.maximumOffset(in: viewport)))
    }

    // MARK: Layout

    private func render() {
        guard let textView else { return }
        isLayingOut = true
        let text = SampleRenderer.render(note, size: textSize)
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
        updateRowLines()
    }

    /// Reads all row positions and puts the text where it belongs in the new layout.
    private func layOut() {
        guard let textView else { return }
        isLayingOut = true
        defer { isLayingOut = false }
        if isCheckingPositions {
            knownOffset = offsetBeforeCheck
            endCheck()
        }

        guard let measurement = LineGeometry.measure(textView, lineStarts: lineStarts) else {
            problem = "The text view is not using TextKit 2."
            return
        }
        let layout = measurement.layout
        let oldViewport = viewport
        laidOutSize = textView.bounds.size
        viewport = Viewport(height: laidOutSize.height, contentHeight: layout.contentHeight)
        textView.contentInset.bottom = stepper.spaceBelowText(viewportHeight: viewport.height)
        positionCheck = PositionCheck(layout: layout, missingLines: measurement.missingLines)
        framesSinceLayout = 0

        do {
            let offset = try place(layout, oldViewport: oldViewport)
            textView.contentOffset.y = offset
            knownOffset = textView.contentOffset.y
        } catch {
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
            let session = try PresenterSession(layout: layout, minutes: note.lines.map(\.minutes))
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
        framesSinceLayout += 1
        guard let textView, session != nil, problem == nil else { return }
        let elapsed = clock.elapsed(at: now())
        if Int(elapsed) != elapsedSeconds { elapsedSeconds = Int(elapsed) }
        updateReadout(elapsed: elapsed)

        if isCheckingPositions { return continueCheck() }

        if isTouching(textView) {
            isScrollingWithoutTouch = false
            beginInteraction()
            return
        }
        if session?.isInteracting == true {
            if isScrollingWithoutTouch, time - lastManualChange < Self.quietPeriod { return }
            isScrollingWithoutTouch = false
            session?.endInteraction(at: elapsed)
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
        guard !isLayingOut, !isWritingOffset, scrollView.bounds.size == laidOutSize else { return }
        let distance = scrollView.contentOffset.y - knownOffset
        guard distance != 0 else { return }
        knownOffset = scrollView.contentOffset.y
        guard !isCheckingPositions else { return }

        beginInteraction()
        session?.scroll(by: distance)
        inactivePlace = nil
        lastManualChange = frameTime
        isScrollingWithoutTouch = !isTouching(scrollView)
        if isScrollingWithoutTouch { positionCheck?.scrolledWithoutTouch() }
    }

    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool { false }

    // MARK: Checks for M0

    /// Scrolls through the whole note once, so that every row is compared, and returns.
    func checkPositions() {
        guard !clock.isRunning, !isCheckingPositions, session?.isInteracting == false, let textView else { return }
        stepper.cancelStep()
        offsetBeforeCheck = knownOffset
        isCheckingPositions = true
        textView.isUserInteractionEnabled = false
        write(0)
        textView.layoutIfNeeded()
    }

    private func continueCheck() {
        let maximum = stepper.maximumOffset(in: viewport)
        if knownOffset < maximum - 1 {
            write(min(knownOffset + viewport.height / 2, maximum))
            textView?.layoutIfNeeded()
        } else {
            write(offsetBeforeCheck)
            endCheck()
        }
    }

    private func endCheck() {
        textView?.isUserInteractionEnabled = true
        isCheckingPositions = false
    }

    func fragmentsDidAppear(_ fragments: [NSTextLayoutFragment]) {
        guard !isLayingOut, let textView, let manager = textView.textLayoutManager,
              textView.bounds.size == laidOutSize, var check = positionCheck
        else { return }
        for fragment in fragments {
            check.compare(LineGeometry.rows(
                of: fragment, manager: manager, containerTop: textView.textContainerInset.top, lineStarts: lineStarts))
        }
        check.heightDifference = textView.contentSize.height - viewport.contentHeight
        if check != positionCheck { positionCheck = check }
    }

    func contentSizeDidChange(from oldSize: CGSize) {
        // The text view may still adopt the new layout in the frame after it.
        guard !isLayingOut, framesSinceLayout > 2, let textView, textView.bounds.size == laidOutSize,
              abs(textView.contentSize.height - oldSize.height) > PositionCheck.tolerance
        else { return }
        positionCheck?.contentHeightChanged()
    }

    private func updateRowLines() {
        guard let textView, let session else { return }
        let path = CGMutablePath()
        if showsRowLines {
            let visible = textView.bounds
            for row in session.layout.rows where row.maxY >= visible.minY && row.minY <= visible.maxY {
                for y in [row.minY, row.maxY] {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: visible.width, y: y))
                }
            }
        }
        rowLines.path = path
    }

    private func updateReadout(elapsed: TimeInterval) {
        guard showsReadout, frameTime - lastReadout >= 0.25, let session,
              let row = session.currentRow(at: elapsed)
        else { return }
        lastReadout = frameTime
        let height = Int((row.center - knownOffset) / viewport.height * 100)
        let schedule = session.isInteracting ? "held" : session.isActive ? "active" : "inactive"
        readout = """
            Estimated line \(row.lineIndex + 1), \(height)% down the screen
            Schedule \(schedule), shifted by \(session.timeShift.formatted(.number.precision(.fractionLength(1)))) s
            """
    }
}
#endif
