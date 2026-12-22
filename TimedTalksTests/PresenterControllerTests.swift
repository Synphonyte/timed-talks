#if os(iOS)
import Testing
import UIKit
@testable import TimedTalks

/// Presents in a real text view, with a clock and frames controlled by the test.
@MainActor
struct PresenterControllerTests {
    @Test func theTextStandsStillAndThenStepsToTheUpperThird() throws {
        let presenter = Presenter()
        presenter.run(seconds: 5)
        #expect(presenter.offset == 0)
        presenter.controller.toggleRunning()

        var steps: [(from: CGFloat, to: CGFloat, frames: Int)] = []
        var frames = 0, still = 0, start: CGFloat = 0
        for _ in 0..<(150 * 60) {
            let before = presenter.offset
            presenter.frame()
            if presenter.offset != before {
                if frames == 0 { start = before }
                #expect(presenter.offset > before)
                frames += 1 + still
                still = 0
            } else if frames > 0 {
                // Where a step is slow it moves by less than a pixel per frame, so it may pause for one.
                still += 1
                if still == 5 {
                    steps.append((start, presenter.offset, frames))
                    frames = 0
                    still = 0
                }
            }
        }
        #expect(presenter.controller.elapsedSeconds == 150)
        #expect(steps.count > 2)
        for step in steps {
            // Each moves the row from the lower to the upper third, in 1.2 s of 60 frames each.
            #expect(abs(step.to - step.from - 200) < 60)
            #expect((60...74).contains(step.frames))
        }
    }

    @Test func pausingStopsTheClock() {
        let presenter = Presenter()
        presenter.controller.toggleRunning()
        presenter.run(seconds: 10)
        presenter.controller.toggleRunning()
        #expect(!presenter.controller.isRunning)
        presenter.run(seconds: 300)
        #expect(presenter.controller.elapsedSeconds == 10)
        #expect(presenter.offset == 0)
        presenter.controller.toggleRunning()
        presenter.run(seconds: 5)
        #expect(presenter.controller.elapsedSeconds == 15)
    }

    /// As with a mouse wheel, which does not report when it is done.
    @Test func scrollingShiftsTheScheduleAndIsShown() throws {
        let presenter = Presenter()
        presenter.controller.toggleRunning()
        presenter.run(seconds: 10)
        let distance = try presenter.top(ofLine: 13) - presenter.top(ofLine: 0)
        presenter.textView.contentOffset.y += distance
        #expect(presenter.controller.shiftDisplay == .hidden)
        presenter.run(seconds: 1)
        // The next section is written for minute 2 and now reached after a few seconds.
        #expect(presenter.controller.shiftDisplay == .minutes(-2))
        #expect(abs(presenter.offset - distance) < 1)

        // Back on the first line, but the wait there until minute 1 is not repeated.
        presenter.textView.contentOffset.y -= distance
        presenter.run(seconds: 1)
        #expect(presenter.controller.shiftDisplay == .minutes(-1))

        presenter.textView.contentOffset.y = try presenter.top(ofLine: 260)
        presenter.run(seconds: 1)
        #expect(presenter.controller.shiftDisplay == .outside)
        let offset = presenter.offset
        presenter.run(seconds: 600)
        #expect(presenter.offset == offset)
    }

    /// Rotating or changing the text size is no manual scroll, and keeps the current line in the zone.
    @Test func aNewLayoutKeepsTheSchedule() throws {
        let presenter = Presenter()
        presenter.controller.toggleRunning()
        presenter.run(seconds: 5 * 60)
        // Otherwise the talk moves on from the heading, by more than the upper third with large text.
        presenter.controller.toggleRunning()
        for (width, height, textSize) in [(700.0, 330.0, 28.0), (390, 600, 28), (390, 600, 40), (390, 600, 20)] {
            presenter.textView.frame.size = CGSize(width: width, height: height)
            presenter.controller.setTextSize(textSize)
            presenter.textView.layoutIfNeeded()
            presenter.run(seconds: 2)
            #expect(presenter.controller.shiftDisplay == .hidden)
            // At minute 5 the heading of the fifth section is spoken.
            let top = try presenter.top(ofLine: 4 * 13) - presenter.offset
            #expect(top > 0 && top < height * 0.7, "\(width) x \(height), \(textSize) pt")
        }
    }

    @Test func aNewLayoutKeepsAShiftWhileTheTalkRuns() throws {
        let presenter = Presenter()
        presenter.controller.toggleRunning()
        presenter.run(seconds: 5 * 60)
        // One section back, which is one minute.
        presenter.textView.contentOffset.y -= try presenter.top(ofLine: 4 * 13) - presenter.top(ofLine: 3 * 13)
        presenter.run(seconds: 1)
        #expect(presenter.controller.shiftDisplay == .minutes(1))
        for size in [CGSize(width: 700, height: 330), CGSize(width: 390, height: 600)] {
            presenter.textView.frame.size = size
            presenter.textView.layoutIfNeeded()
            presenter.run(seconds: 1)
            #expect(presenter.controller.shiftDisplay == .minutes(1))
        }
        // The heading for minute 7 is reached at minute 8, give or take the rounding of the offset.
        presenter.run(seconds: 8 * 60 - presenter.time)
        let top = try presenter.top(ofLine: 6 * 13) - presenter.offset
        #expect(top > 0 && top < 450)
    }

    @Test func aMovingStepIsFinishedWhilePaused() {
        let presenter = Presenter()
        presenter.controller.toggleRunning()
        for _ in 0..<(300 * 60) where presenter.offset == 0 { presenter.frame() }
        presenter.run(seconds: 0.3)
        let start = presenter.offset
        #expect(start > 0 && start < 150)
        presenter.controller.toggleRunning()
        presenter.run(seconds: 2)
        let end = presenter.offset
        #expect(end > start + 50)
        presenter.run(seconds: 60)
        #expect(presenter.offset == end)
    }

    @Test func aMissingRowPreventsOpeningUntilItIsFound() {
        let presenter = Presenter(missingLines: [13])
        #expect(presenter.controller.problem != nil)
        presenter.missingLines = []
        presenter.textView.frame.size.width = 500
        presenter.textView.layoutIfNeeded()
        #expect(presenter.controller.problem == nil)
        presenter.controller.toggleRunning()
        presenter.run(seconds: 150)
        #expect(presenter.offset > 0)
    }

    @Test func aRunningTalkContinuesWithoutAMissingRow() throws {
        let presenter = Presenter()
        presenter.controller.toggleRunning()
        presenter.run(seconds: 5 * 60)
        presenter.missingLines = [5 * 13]
        presenter.textView.frame.size.width = 500
        presenter.textView.layoutIfNeeded()
        #expect(presenter.controller.problem == nil)
        presenter.run(seconds: 2 * 60)
        let top = try presenter.top(ofLine: 6 * 13) - presenter.offset
        #expect(top > 0 && top < 450)
    }

    /// Without any row there is nothing to show, but the talk is not lost.
    @Test func aTalkContinuesAfterAFailedLayout() throws {
        let presenter = Presenter()
        presenter.controller.toggleRunning()
        presenter.run(seconds: 5 * 60)
        presenter.missingLines = Set(Note.mixedRows.lines.indices)
        presenter.textView.frame.size = CGSize(width: 700, height: 330)
        presenter.textView.layoutIfNeeded()
        presenter.run(seconds: 1)
        #expect(presenter.controller.problem != nil)
        presenter.missingLines = []
        presenter.textView.frame.size = CGSize(width: 390, height: 600)
        presenter.textView.layoutIfNeeded()
        #expect(presenter.controller.problem == nil)
        #expect(presenter.controller.shiftDisplay == .hidden)
        presenter.run(seconds: 2 * 60 - 1)
        #expect(presenter.controller.shiftDisplay == .hidden)
        let top = try presenter.top(ofLine: 6 * 13) - presenter.offset
        #expect(top > 0 && top < 450)
    }

    /// The display link stops in the background, but the talk goes on.
    @Test func afterABreakInTheBackgroundOneStepCatchesUp() throws {
        let presenter = Presenter()
        presenter.controller.toggleRunning()
        presenter.run(seconds: 10)
        presenter.time += 6 * 60 - 10
        presenter.run(seconds: 1.5)
        let center = try presenter.top(ofLine: 5 * 13) - presenter.offset
        #expect(abs(center - 200) < 40)
        #expect(presenter.controller.shiftDisplay == .hidden)
    }

    @Test func theStatusBarDoesNotScrollToTheTop() {
        let presenter = Presenter()
        #expect(!presenter.textView.scrollsToTop)
        #expect(!presenter.controller.scrollViewShouldScrollToTop(presenter.textView))
        #expect(presenter.textView.textLayoutManager != nil)
        #expect(!presenter.textView.isEditable)
    }

    @Test func conflictsAreRefused() {
        let presenter = Presenter(note: Note(lines: [
            NoteLine(text: "a", timestamp: TalkTimestamp(minutes: 2)),
            NoteLine(text: "b", timestamp: TalkTimestamp(minutes: 1)),
        ]))
        #expect(presenter.controller.problem != nil)
    }

    @Test(arguments: ["", "```", "- "])
    func aTimestampOnALastLineWithoutTextIsPresented(text: String) {
        let presenter = Presenter(note: Note(lines: [
            NoteLine(text: "a"), NoteLine(text: text, timestamp: TalkTimestamp(minutes: 1)),
        ]))
        #expect(presenter.controller.problem == nil)
    }
}

@MainActor
private final class Presenter {
    let controller: PresenterController
    let textView = PresenterTextView(usingTextLayoutManager: true)
    private let window: UIWindow
    private let state = State()

    @MainActor
    private final class State {
        var time: TimeInterval = 0
        var missingLines: Set<Int> = []
    }

    init(note: Note = .mixedRows, missingLines: Set<Int> = []) {
        state.missingLines = missingLines
        controller = PresenterController(
            note: note, now: { [state] in state.time },
            measure: { [state] textView, lineStarts in
                guard var result = LineGeometry.measure(textView, lineStarts: lineStarts) else { return nil }
                result.layout = RowLayout(rows: result.layout.rows.filter { !state.missingLines.contains($0.lineIndex) })
                return result
            })
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        window.rootViewController?.view.addSubview(textView)
        controller.attach(textView)
        controller.setTextSize(28)
        textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        textView.layoutIfNeeded()
    }

    var time: TimeInterval {
        get { state.time }
        set { state.time = newValue }
    }

    /// Lines for which the next layout reports no row.
    var missingLines: Set<Int> {
        get { state.missingLines }
        set { state.missingLines = newValue }
    }

    var offset: CGFloat { textView.contentOffset.y }

    func frame() {
        // Adding up 1/60 would drift, and whole seconds would come a frame late.
        time = ((time * 60).rounded() + 1) / 60
        controller.tick(at: time)
    }

    func run(seconds: TimeInterval) {
        for _ in 0..<Int((seconds * 60).rounded()) { frame() }
    }

    /// The top of the first row of a line, in content space.
    func top(ofLine line: Int) throws -> CGFloat {
        let layout = try #require(
            LineGeometry.measure(textView, lineStarts: LineGeometry.lineStarts(of: textView.text))).layout
        return try #require(layout.firstRow(ofLine: line)).minY
    }
}
#endif
