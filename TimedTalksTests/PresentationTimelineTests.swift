import Foundation
import Testing
@testable import TimedTalks

struct PresentationTimelineTests {
    /// Row centers are at 10, 30, 50, …
    private func timeline(_ values: [Int: Int], lines: Int = 20) throws -> PresentationTimeline {
        try PresentationTimeline(layout: .lines(lines), minutes: timestamps(values, count: lines))
    }

    @Test func hitsAnchorsExactlyAndIsLinearInBetween() throws {
        let timeline = try timeline([5: 1, 15: 3])
        #expect(timeline.position(at: 0) == 10)
        #expect(timeline.position(at: 30) == 60)
        #expect(timeline.position(at: 60) == 110)
        #expect(timeline.position(at: 120) == 210)
        #expect(timeline.position(at: 180) == 310)
    }

    @Test func holdsAtBothEnds() throws {
        let timeline = try timeline([5: 1])
        #expect(timeline.position(at: -10) == 10)
        #expect(timeline.position(at: 5000) == 110)
    }

    @Test func explicitZeroReplacesTheImplicitStart() throws {
        let timeline = try timeline([4: 0, 10: 1])
        #expect(timeline.anchors.count == 2)
        #expect(timeline.position(at: 0) == 90)
        #expect(timeline.time(at: 10, closestTo: 0) == nil)
    }

    @Test func usesTheFirstRowOfAWrappedLine() throws {
        let timeline = try PresentationTimeline(layout: .uniform(rowsPerLine: [3, 4]), minutes: [nil, 1])
        #expect(timeline.position(at: 60) == 70)
    }

    @Test(arguments: [[2: 3, 5: 1], [2: 3, 5: 3]])
    func rejectsConflicts(values: [Int: Int]) {
        #expect(throws: PresentationTimeline.BuildError.conflictingTimestamps) { try timeline(values) }
    }

    @Test func rejectsEmptyText() {
        #expect(throws: PresentationTimeline.BuildError.noText) {
            try PresentationTimeline(layout: RowLayout(rows: []), minutes: [])
        }
    }

    @Test func aTimestampWithoutARowIsAnError() {
        // Line 1 has no height, so the layout has no row for it.
        let layout = RowLayout(rows: [
            VisualRow(lineIndex: 0, characters: 0..<5, minY: 0, maxY: 20),
            VisualRow(lineIndex: 1, characters: 5..<6, minY: 20, maxY: 20),
            VisualRow(lineIndex: 2, characters: 6..<9, minY: 20, maxY: 40),
        ])
        #expect(throws: PresentationTimeline.BuildError.missingRow(line: 1)) {
            try PresentationTimeline(layout: layout, minutes: [0, 1, 2])
        }
    }

    @Test func withoutTimestampsItStaysAtTheFirstRow() throws {
        #expect(try timeline([:]).position(at: 600) == 10)
    }

    @Test func inversionRoundTrips() throws {
        let timeline = try timeline([3: 1, 5: 4, 18: 6])
        for time in stride(from: 0.0, through: 360, by: 7) {
            let inverse = try #require(timeline.time(at: timeline.position(at: time), closestTo: 0))
            #expect(abs(inverse - time) < 1e-6)
        }
        #expect(timeline.time(at: 9, closestTo: 0) == nil)
        #expect(timeline.time(at: 371, closestTo: 0) == nil)
    }

    @Test func aTimestampOnTheFirstLineHoldsItThere() throws {
        let timeline = try timeline([0: 2, 10: 3])
        #expect(timeline.position(at: 100) == 10)
        #expect(timeline.position(at: 150) == 110)
        #expect(timeline.time(at: 10, closestTo: 70) == 70)
        #expect(timeline.time(at: 10, closestTo: 500) == 120)
    }
}
