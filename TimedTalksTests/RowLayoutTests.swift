import Foundation
import Testing
@testable import TimedTalks

struct RowLayoutTests {
    @Test func closestRowPrefersTheUpperOneInTheMiddle() {
        let layout = RowLayout.lines(3)
        #expect(layout.row(closestTo: 20)?.lineIndex == 0)
        #expect(layout.row(closestTo: 20.1)?.lineIndex == 1)
        #expect(layout.row(closestTo: -100)?.lineIndex == 0)
        #expect(layout.row(closestTo: 1000)?.lineIndex == 2)
    }

    @Test func rowsWithoutHeightAreSkipped() {
        let layout = RowLayout(rows: [
            VisualRow(lineIndex: 0, characters: 0..<5, minY: 0, maxY: 20),
            VisualRow(lineIndex: 1, characters: 5..<6, minY: 20, maxY: 20),
            VisualRow(lineIndex: 2, characters: 6..<9, minY: 20, maxY: 40),
        ])
        #expect(layout.rows.map(\.lineIndex) == [0, 2])
        #expect(layout.firstRow(ofLine: 1) == nil)
        #expect(layout.contentHeight == 40)
    }

    @Test func firstRowOfWrappedLine() {
        let layout = RowLayout.uniform(rowsPerLine: [3, 2, 1])
        #expect(layout.firstRow(ofLine: 1)?.minY == 60)
        #expect(layout.firstRow(ofLine: 2)?.minY == 100)
        #expect(layout.firstRow(ofLine: 3) == nil)
    }

    @Test func conversionStaysAtTheSameCharacter() {
        let wide = RowLayout.uniform(rowsPerLine: [4], charactersPerRow: 10)
        let narrow = RowLayout.uniform(rowsPerLine: [8], charactersPerRow: 5)
        // The third row has characters 20..<30 with 25 in the middle, the sixth narrow row 25..<30.
        #expect(wide.convert(50, to: narrow) == 110)
    }

    @Test func conversionKeepsTheDistanceOutsideOfTheText() {
        let old = RowLayout.lines(3)
        let new = RowLayout.lines(3, rowHeight: 50)
        #expect(old.convert(75, to: new) == 165)
        #expect(old.convert(-8, to: new) == -8)
    }
}
