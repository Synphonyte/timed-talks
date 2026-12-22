import Foundation
import Testing
@testable import TimedTalks

struct PresenterSessionTests {
    /// 40 lines with centers at 10, 30, 50, … moving by 100 pt per minute.
    private func session(_ values: [Int: Int] = [5: 1, 10: 2, 30: 6]) throws -> PresenterSession {
        try PresenterSession(layout: .lines(40), minutes: timestamps(values, count: 40))
    }

    private func scroll(_ session: inout PresenterSession, by distances: CGFloat..., at time: TimeInterval) {
        session.beginInteraction(at: time)
        for distance in distances { session.scroll(by: distance) }
        session.endInteraction(at: time)
    }

    @Test func refusesConflicts() {
        #expect(throws: PresentationTimeline.BuildError.conflictingTimestamps) { try session([5: 2, 6: 1]) }
    }

    @Test func scrollingShiftsTheScheduleByTheScrolledText() throws {
        var session = try session()
        scroll(&session, by: 60, 40, at: 60)
        #expect(session.position(at: 60) == 210)
        #expect(abs(session.timeShift + 60) < 1e-9)
        // The gap to the next timestamp is unchanged: 4 minutes from line 10 to line 30.
        #expect(abs(session.position(at: 60 + 240) - 610) < 1e-6)

        scroll(&session, by: -100, at: 60)
        #expect(abs(session.timeShift) < 1e-9)
    }

    @Test func aSmallNudgeHasASmallEffect() throws {
        var session = try session()
        scroll(&session, by: 5, at: 90)
        #expect(abs(session.timeShift + 3) < 1e-9)
    }

    @Test func holdingTheTextHoldsTheSchedule() throws {
        var session = try session()
        session.beginInteraction(at: 60)
        #expect(session.position(at: 75) == 110)
        session.endInteraction(at: 80)
        #expect(session.position(at: 80) == 110)
        #expect(session.timeShift == 20)
    }

    @Test func aTouchKeepsTheWaitOnTheFirstLine() throws {
        var session = try session([0: 2, 10: 3])
        // A tap before Start.
        session.beginInteraction(at: 0)
        session.endInteraction(at: 0)
        #expect(session.timeShift == 0)
        #expect(session.position(at: 120) == 10)
        // Holding the text for 10 s in the middle of the wait.
        session.beginInteraction(at: 60)
        session.endInteraction(at: 70)
        #expect(session.timeShift == 10)
        #expect(session.position(at: 130) == 10)
        #expect(session.position(at: 160) == 110)
    }

    @Test func scrollingToTheTopRewindsOnlyPartially() throws {
        var session = try session()
        scroll(&session, by: -200, at: 180)
        #expect(session.isActive)
        #expect(abs(session.position(at: 180) - 110) < 1e-6)
    }

    @Test func leavingTheTimestampsAndReturningRestoresTheExactPlace() throws {
        var session = try session()
        scroll(&session, by: 500, at: 180)
        #expect(!session.isActive)
        #expect(session.timeShift == 0)
        #expect(session.position(at: 400) == session.position(at: 180))
        scroll(&session, by: 100, at: 200)
        scroll(&session, by: -300, at: 210)
        #expect(session.isActive)
        scroll(&session, by: -300, at: 210)
        #expect(abs(session.position(at: 210) - 310) < 1e-6)
    }

    @Test func aboveATimestampOfZeroTheScheduleIsInactive() throws {
        var session = try session([10: 0, 20: 2])
        scroll(&session, by: -100, at: 0)
        #expect(!session.isActive)
        scroll(&session, by: 100, at: 30)
        #expect(session.isActive)
        #expect(session.position(at: 30) == 210)
    }

    @Test func roundingOfOffsetsDoesNotDeactivateTheSchedule() throws {
        var session = try session()
        scroll(&session, by: 30, -30.2, at: 0)
        #expect(session.isActive)
        #expect(session.position(at: 0) == 10)
    }

    @Test func relayoutKeepsTheTimeShift() throws {
        var session = try session()
        scroll(&session, by: 50, at: 60)
        let shift = session.timeShift, row = session.currentRow(at: 60)?.lineIndex
        try session.relayout(.lines(40, rowHeight: 50))
        #expect(session.timeShift == shift)
        #expect(session.currentRow(at: 60)?.lineIndex == row)
    }

    @Test func aMissingRowPreventsOpeningButNotContinuing() throws {
        let complete = RowLayout.lines(40)
        let incomplete = RowLayout(rows: complete.rows.filter { $0.lineIndex != 10 })
        #expect(throws: PresentationTimeline.BuildError.missingRow(line: 10)) {
            try PresenterSession(layout: incomplete, minutes: timestamps([5: 1, 10: 2, 30: 6], count: 40))
        }

        var session = try session()
        try session.relayout(incomplete)
        #expect(session.timeline.anchors.map(\.time) == [0, 60, 360])
        try session.relayout(complete)
        #expect(session.timeline.anchors.map(\.time) == [0, 60, 120, 360])
    }

    @Test func theInactivePlaceSurvivesManyRelayouts() throws {
        var session = try session()
        scroll(&session, by: 505, at: 180)
        let layout = session.layout, position = session.position(at: 180)
        for charactersPerRow in 3..<20 {
            try session.relayout(.uniform(
                rowsPerLine: Array(repeating: 400 / charactersPerRow / 40 + 1, count: 40),
                charactersPerRow: charactersPerRow))
        }
        try session.relayout(layout)
        #expect(!session.isActive)
        #expect(session.position(at: 180) == position)
    }

    @Test func aPlaceBelowTheTextKeepsItsDistance() throws {
        var session = try session()
        scroll(&session, by: 530, at: 180)
        try session.relayout(.lines(40, rowHeight: 40))
        #expect(session.position(at: 180) == 1640)
    }

    // MARK: - Shift in the top bar

    @Test(arguments: [
        (0, .hidden), (29, .hidden), (30, .minutes(1)), (89, .minutes(1)), (90, .minutes(2)), (600, .minutes(10)),
    ] as [(TimeInterval, ShiftDisplay)])
    func holdingTheTextShowsLaterTimes(seconds: TimeInterval, expected: ShiftDisplay) throws {
        var session = try session()
        session.beginInteraction(at: 60)
        #expect(session.shiftDisplay == .hidden)
        session.endInteraction(at: 60 + seconds)
        #expect(session.shiftDisplay == expected)
    }

    @Test func scrollingAheadShowsEarlierTimes() throws {
        var session = try session()
        session.beginInteraction(at: 90)
        session.scroll(by: 210)
        // Only at the end, not while the text is moving.
        #expect(session.shiftDisplay == .hidden)
        session.endInteraction(at: 90)
        #expect(session.shiftDisplay == .minutes(-2))
        scroll(&session, by: -210, at: 90)
        #expect(session.shiftDisplay == .hidden)
        scroll(&session, by: 49, at: 90)
        #expect(session.shiftDisplay == .hidden)
    }

    @Test func outsideOfTheTimestampsThereIsNoShift() throws {
        var session = try session()
        scroll(&session, by: 1000, at: 60)
        #expect(session.shiftDisplay == .outside)
        scroll(&session, by: -1000, at: 180)
        #expect(session.shiftDisplay == .minutes(2))
    }

    @Test func withoutTimestampsNothingIsShown() throws {
        var session = try session([:])
        scroll(&session, by: 200, at: 100)
        #expect(!session.isActive)
        #expect(session.shiftDisplay == .hidden)
    }

    @Test func theShiftIsDescribed() {
        #expect(ShiftDisplay.hidden.label == nil)
        #expect(ShiftDisplay.minutes(2).label == "+2 min")
        #expect(ShiftDisplay.minutes(-1).label == "−1 min")
        #expect(ShiftDisplay.outside.label == "–")
        #expect(ShiftDisplay.minutes(2).accessibilityLabel == "2 minutes later than planned")
        #expect(ShiftDisplay.minutes(-1).accessibilityLabel == "1 minute earlier than planned")
        #expect(ShiftDisplay.outside.accessibilityLabel == "Outside the schedule")
    }
}
