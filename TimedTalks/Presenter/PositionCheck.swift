import Foundation

/// M0 only: compares the row positions computed up front with those the text view reports once the
/// rows are on the screen, and records whether the scrolling area changes by itself.
struct PositionCheck: Equatable, Sendable {
    /// Allowed difference in points.
    static let tolerance: CGFloat = 1

    let layout: RowLayout
    /// Source lines for which the text view reported no row, so that one had to be guessed.
    let missingLines: [Int]

    private(set) var checkedRows: Set<Int> = []
    private(set) var largestDifference: CGFloat = 0
    /// Rows on the screen that do not exist in the computed layout, e.g. other line breaks.
    private(set) var unknownRows: Set<Int> = []
    /// How often the content height changed although nothing was laid out again.
    private(set) var heightChanges = 0
    /// Scrolling without a touch. Expected with mouse wheel or keyboard, otherwise a jump.
    private(set) var scrollsWithoutTouch = 0
    /// Content height of the text view minus the computed height.
    var heightDifference: CGFloat = 0

    init(layout: RowLayout, missingLines: [Int]) {
        self.layout = layout
        self.missingLines = missingLines
    }

    var isComplete: Bool { checkedRows.count == layout.rows.count }

    var isExact: Bool {
        isComplete && missingLines.isEmpty && unknownRows.isEmpty && heightChanges == 0
            && largestDifference <= Self.tolerance && abs(heightDifference) <= Self.tolerance
    }

    mutating func compare(_ visibleRows: [VisualRow]) {
        for row in visibleRows where row.height > 0 {
            let start = row.characters.lowerBound
            guard let expected = layout.row(startingAt: start), expected.characters == row.characters else {
                unknownRows.insert(start)
                continue
            }
            checkedRows.insert(start)
            largestDifference = max(
                largestDifference, abs(expected.minY - row.minY), abs(expected.maxY - row.maxY))
        }
    }

    mutating func contentHeightChanged() { heightChanges += 1 }
    mutating func scrolledWithoutTouch() { scrollsWithoutTouch += 1 }
}
