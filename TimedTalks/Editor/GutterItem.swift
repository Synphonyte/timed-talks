import Foundation

/// What the gutter shows next to a line: its timestamp, or the button to add one.
struct GutterItem: Identifiable, Equatable, Sendable {
    /// The ID of the line.
    let id: NoteLine.ID
    let lineIndex: Int
    let timestamp: TalkTimestamp?
    let conflict: TimestampConflicts.Reason?
    let isFocused: Bool
    /// The middle of the first row of the line, in content space.
    let center: CGFloat
    /// The part of the gutter that belongs to the item. `center` is not always in the middle of it.
    private(set) var minY: CGFloat
    private(set) var maxY: CGFloat

    /// Large enough for a finger.
    static let height: CGFloat = 44

    /// The items of the lines on the screen, from top to bottom: all lines with a timestamp, and the
    /// focused line.
    static func items(
        rows: [VisualRow], lines: [NoteLine], conflicts: TimestampConflicts, focusedLine: Int?
    ) -> [GutterItem] {
        var items: [GutterItem] = []
        var lastLine: Int?
        // Only the first row of a line counts.
        for row in rows where row.lineIndex != lastLine && lines.indices.contains(row.lineIndex) {
            lastLine = row.lineIndex
            let line = lines[row.lineIndex], isFocused = row.lineIndex == focusedLine
            guard isFocused || line.timestamp != nil else { continue }
            items.append(GutterItem(
                id: line.id, lineIndex: row.lineIndex, timestamp: line.timestamp,
                conflict: conflicts.reasons[row.lineIndex], isFocused: isFocused,
                center: row.center, minY: row.center - height / 2, maxY: row.center + height / 2))
        }
        // Items of lines close together share the space between them.
        for (above, below) in zip(items.indices, items.indices.dropFirst())
        where items[above].maxY > items[below].minY {
            let border = (items[above].maxY + items[below].minY) / 2
            items[above].maxY = border
            items[below].minY = border
        }
        return items
    }

    var accessibilityLabel: String {
        guard let timestamp else { return "Add timestamp to line \(lineIndex + 1)" }
        let label = "Line \(lineIndex + 1), \(timestamp.spokenLabel)"
        return conflict.map { "\(label), conflict: \($0.message)" } ?? label
    }
}
