import Foundation
import Testing
@testable import TimedTalks

struct PositionCheckTests {
    @Test func reportsDifferencesAndUnknownRows() {
        let layout = RowLayout.lines(3)
        var check = PositionCheck(layout: layout, missingLines: [])
        check.compare(Array(layout.rows.prefix(2)))
        #expect(!check.isComplete)
        check.compare(layout.rows)
        #expect(check.isExact)

        var moved = layout.rows[1]
        moved.minY += 3
        moved.maxY += 3
        check.compare([moved])
        #expect(check.largestDifference == 3)
        #expect(!check.isExact)

        check.compare([VisualRow(lineIndex: 0, characters: 4..<8, minY: 0, maxY: 20)])
        #expect(check.unknownRows == [4])
    }
}
