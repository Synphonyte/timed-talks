import Foundation
import Testing
@testable import TimedTalks

struct ScrollStepperTests {
    /// Marks at 100 and 200.
    private let viewport = Viewport(height: 300, contentHeight: 2000)

    private func next(
        _ stepper: inout ScrollStepper, at time: TimeInterval, offset: CGFloat = 0, center: CGFloat,
        canStart: Bool = true
    ) -> CGFloat? {
        stepper.nextOffset(at: time, offset: offset, currentRowCenter: center, in: viewport, canStart: canStart)
    }

    @Test func standsStillAboveTheLowerMarkAndStepsExactlyAtIt() {
        var stepper = ScrollStepper()
        #expect(next(&stepper, at: 0, center: 199.9) == nil)
        #expect(stepper.step == nil)
        #expect(next(&stepper, at: 0, center: 200) == 0)
        #expect(stepper.step?.to == 100)
    }

    @Test func easesToTheUpperMarkAndEnds() throws {
        var stepper = ScrollStepper()
        _ = next(&stepper, at: 10, center: 210)
        let quarter = try #require(next(&stepper, at: 10.3, center: 210))
        let half = try #require(next(&stepper, at: 10.6, center: 210))
        #expect(quarter > 0 && quarter < 27.5)
        #expect(abs(half - 55) < 1e-6)
        #expect(next(&stepper, at: 11.3, center: 210) == 110)
        #expect(stepper.step == nil)
        #expect(next(&stepper, at: 11.4, offset: 110, center: 210) == nil)
    }

    @Test func aMovingStepIsFinishedWhilePausedAndKeepsItsTarget() {
        var stepper = ScrollStepper()
        #expect(next(&stepper, at: 0, center: 210, canStart: false) == nil)
        _ = next(&stepper, at: 0, center: 210)
        #expect(next(&stepper, at: 1.3, center: 500, canStart: false) == 110)
    }

    @Test func theLastRowReachesTheUpperMark() {
        let stepper = ScrollStepper()
        #expect(stepper.targetOffset(forRowAt: 1990, in: viewport) == 1890)
        #expect(stepper.maximumOffset(in: viewport) == 1900)
        // The scrollable height is the text plus the space below it.
        #expect(abs(2000 + stepper.spaceBelowText(viewportHeight: 300) - 300 - 1900) < 1e-9)
    }

    @Test func noStepDuringTheGracePeriod() {
        var stepper = ScrollStepper()
        _ = next(&stepper, at: 0, center: 210)
        stepper.cancelStep()
        stepper.manualScrollEnded(at: 1)
        #expect(next(&stepper, at: 2.9, center: 210) == nil)
        #expect(next(&stepper, at: 3, center: 210) == 0)
    }

    @Test func opensAtTheTopUnlessTheStartIsFurtherDown() {
        let stepper = ScrollStepper()
        #expect(stepper.initialOffset(forRowAt: 150, in: viewport) == 0)
        #expect(stepper.initialOffset(forRowAt: 600, in: viewport) == 500)
    }

    @Test func denseTextNeverFallsBehind() {
        var stepper = ScrollStepper()
        var offset: CGFloat = 0, steps = 0
        // 100 pt per second, which is far more than anyone can say.
        for frame in 0...2500 {
            let time = Double(frame) / 120
            let center = min(1990, 10 + CGFloat(time) * 100)
            let wasMoving = stepper.step != nil
            if let new = next(&stepper, at: time, offset: offset, center: center) {
                #expect(new >= offset)
                offset = new
            }
            if !wasMoving, stepper.step != nil { steps += 1 }
            #expect(center - offset < 300, "The current row left the screen")
        }
        #expect(steps > 5)
        #expect(1990 - offset < 200)
    }
}
