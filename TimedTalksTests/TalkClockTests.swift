import Testing
@testable import TimedTalks

struct TalkClockTests {
    @Test func excludesPauses() {
        var clock = TalkClock()
        #expect(clock.elapsed(at: 100) == 0)
        clock.start(at: 100)
        #expect(clock.elapsed(at: 130) == 30)
        clock.pause(at: 130)
        #expect(clock.elapsed(at: 500) == 30)
        clock.start(at: 500)
        #expect(clock.elapsed(at: 510) == 40)
    }
}
