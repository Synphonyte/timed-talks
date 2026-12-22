import Foundation
import Testing
@testable import TimedTalks

struct GutterItemTests {
    private func items(_ minutes: [Int?], rowsPerLine: [Int], rowHeight: CGFloat = 20, focusedLine: Int?) -> [GutterItem] {
        let lines = minutes.map { NoteLine(text: "text", timestamp: $0.map { TalkTimestamp(minutes: $0) }) }
        return GutterItem.items(
            rows: RowLayout.uniform(rowsPerLine: rowsPerLine, rowHeight: rowHeight).rows, lines: lines,
            conflicts: TimestampConflicts(lines.map(\.timestamp)), focusedLine: focusedLine)
    }

    @Test func linesWithATimestampAndTheFocusedLineHaveAnItem() {
        let items = items([1, nil, nil, 5], rowsPerLine: [1, 3, 1, 2], focusedLine: 2)
        #expect(items.map(\.lineIndex) == [0, 2, 3])
        #expect(items.map(\.isFocused) == [false, true, false])
        // Next to the first row of the line.
        #expect(items.map(\.center) == [10, 90, 110])
    }

    @Test func itemsAreLargeButDoNotOverlap() {
        let items = items([1, nil, nil, nil, nil, 5, 4], rowsPerLine: [1, 1, 1, 1, 1, 1, 1], focusedLine: 0)
        #expect(items.map(\.minY) == [-12, 88, 120])
        #expect(items.map(\.maxY) == [32, 120, 152])
        #expect(items.map { $0.conflict != nil } == [false, false, true])
    }

    /// While the text is being changed the rows may be older than the lines.
    @Test func rowsOfMissingLinesAreIgnored() {
        #expect(items([1], rowsPerLine: [1, 1, 1], focusedLine: 2).map(\.lineIndex) == [0])
    }

    @Test func labelsNameLineAndTime() {
        let items = items([5, nil, 1], rowsPerLine: [1, 1, 1], focusedLine: 1)
        #expect(items.map(\.accessibilityLabel) == [
            "Line 1, 5 minutes", "Add timestamp to line 2",
            "Line 3, 1 minute, conflict: Not later than line 1 (5 min)",
        ])
    }
}
