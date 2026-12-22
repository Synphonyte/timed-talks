import Foundation

/// Answers which position of the text is being spoken at a given time.
///
/// Positions are vertical points in content space, times are seconds since the start of the talk.
struct PresentationTimeline: Equatable, Sendable {
    struct Anchor: Equatable, Sendable {
        var time: TimeInterval
        var position: CGFloat
    }

    enum BuildError: Error, Equatable {
        case noText
        /// Timestamps do not strictly increase from top to bottom.
        case conflictingTimestamps
        /// The layout has no row for a line with a timestamp. `LineGeometry` prevents this.
        case missingRow(line: Int)
    }

    /// Never empty. Times strictly increase. Positions do too, except that the implicit start and a
    /// timestamp on the first line share the position of the first row.
    let anchors: [Anchor]

    /// - Parameter minutes: The timestamp of each source line, in document order.
    init(layout: RowLayout, minutes: [Int?]) throws(BuildError) {
        guard let firstRow = layout.rows.first else { throw .noText }
        var anchors: [Anchor] = []
        for (index, minute) in minutes.enumerated() {
            guard let minute else { continue }
            guard let row = layout.firstRow(ofLine: index) else { throw .missingRow(line: index) }
            let anchor = Anchor(time: TimeInterval(minute) * 60, position: row.center)
            if let previous = anchors.last, previous.time >= anchor.time {
                throw .conflictingTimestamps
            }
            anchors.append(anchor)
        }
        if anchors.first?.time != 0 {
            anchors.insert(Anchor(time: 0, position: firstRow.center), at: 0)
        }
        self.anchors = anchors
    }

    /// Positions that belong to a time.
    var positions: ClosedRange<CGFloat> {
        anchors[0].position...anchors[anchors.count - 1].position
    }

    /// Linear between the anchors, and constant before the first and after the last one.
    func position(at time: TimeInterval) -> CGFloat {
        guard let next = anchors.firstIndex(where: { $0.time > time }) else {
            return anchors[anchors.count - 1].position
        }
        guard next > 0 else { return anchors[0].position }
        let from = anchors[next - 1], to = anchors[next]
        let fraction = (time - from.time) / (to.time - from.time)
        return from.position + CGFloat(fraction) * (to.position - from.position)
    }

    /// The inverse of `position(at:)`, or `nil` outside of `positions`.
    ///
    /// The text can stay on the first row for a while (see `anchors`). That position belongs to
    /// several times, of which the one closest to `reference` is returned.
    func time(at position: CGFloat, closestTo reference: TimeInterval) -> TimeInterval? {
        guard positions.contains(position) else { return nil }
        if let first = anchors.firstIndex(where: { $0.position == position }),
           let last = anchors.lastIndex(where: { $0.position == position }) {
            return min(max(reference, anchors[first].time), anchors[last].time)
        }
        guard let next = anchors.firstIndex(where: { $0.position > position }), next > 0 else { return nil }
        let from = anchors[next - 1], to = anchors[next]
        let fraction = (position - from.position) / (to.position - from.position)
        return from.time + TimeInterval(fraction) * (to.time - from.time)
    }
}
