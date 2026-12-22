import Foundation

/// The schedule of one presentation, including the corrections made by manual scrolling.
/// It works on copies and never changes the note.
struct PresenterSession: Equatable, Sendable {
    let minutes: [Int?]
    private(set) var layout: RowLayout
    private(set) var timeline: PresentationTimeline

    /// Seconds by which all timestamps are shifted.
    private(set) var timeShift: TimeInterval = 0
    /// False after scrolling to where no timestamps apply: below the last one, or above one of 0.
    private(set) var isActive = true
    private(set) var isInteracting = false
    /// The virtual position: where "now" is while the text is scrolled or the schedule is inactive.
    private var virtualPosition: CGFloat = 0
    /// Where `virtualPosition` was last set by the user.
    private var virtualPlace: PlaceInText?

    /// Schedule time at which the text was last touched while the schedule was active.
    private var heldTime: TimeInterval = 0

    /// Offsets are rounded to pixels, so scrolling back rarely returns to exactly the same position.
    private static let tolerance: CGFloat = 0.5

    init(layout: RowLayout, minutes: [Int?]) throws(PresentationTimeline.BuildError) {
        self.minutes = minutes
        self.layout = layout
        timeline = try PresentationTimeline(layout: layout, minutes: minutes)
    }

    /// The estimated position in the text, in content space.
    func position(at elapsed: TimeInterval) -> CGFloat {
        isActive && !isInteracting ? timeline.position(at: elapsed - timeShift) : virtualPosition
    }

    func currentRow(at elapsed: TimeInterval) -> VisualRow? {
        layout.row(closestTo: position(at: elapsed))
    }

    // MARK: Manual scrolling

    mutating func beginInteraction(at elapsed: TimeInterval) {
        guard !isInteracting else { return }
        virtualPosition = position(at: elapsed)
        if isActive { heldTime = elapsed - timeShift }
        virtualPlace = nil
        isInteracting = true
    }

    mutating func scroll(by distance: CGFloat) {
        guard isInteracting else { return }
        virtualPosition += distance
        virtualPlace = nil
    }

    /// Shifts the timestamps so that the place where the user left the text becomes "now".
    mutating func endInteraction(at elapsed: TimeInterval) {
        guard isInteracting else { return }
        isInteracting = false
        let range = timeline.positions
        var position = virtualPosition
        if abs(position - range.lowerBound) <= Self.tolerance { position = range.lowerBound }
        if abs(position - range.upperBound) <= Self.tolerance { position = range.upperBound }
        if let time = timeline.time(at: position, closestTo: heldTime) {
            timeShift = elapsed - time
            isActive = true
        } else {
            isActive = false
        }
    }

    // MARK: Layout changes

    /// Adopts new row positions of the same text. The time shift stays as it is.
    ///
    /// A timestamp whose line has no row in the new layout is left out until the next one: unlike
    /// when the presenter opens, a running talk must not be stopped by it.
    mutating func relayout(_ newLayout: RowLayout) throws(PresentationTimeline.BuildError) {
        let known = minutes.indices.map { newLayout.firstRow(ofLine: $0) == nil ? nil : minutes[$0] }
        timeline = try PresentationTimeline(layout: newLayout, minutes: known)
        let place = virtualPlace ?? PlaceInText(layout: layout, position: virtualPosition)
        virtualPlace = place
        virtualPosition = place.position(in: newLayout)
        layout = newLayout
    }
}
