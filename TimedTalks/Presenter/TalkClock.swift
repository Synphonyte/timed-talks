import Foundation

/// Elapsed time of the talk without pauses. `now` is seconds of a monotonic clock.
struct TalkClock: Equatable, Sendable {
    private var accumulated: TimeInterval = 0
    private var startedAt: TimeInterval?

    var isRunning: Bool { startedAt != nil }

    func elapsed(at now: TimeInterval) -> TimeInterval {
        accumulated + (startedAt.map { max(0, now - $0) } ?? 0)
    }

    mutating func start(at now: TimeInterval) {
        if startedAt == nil { startedAt = now }
    }

    mutating func pause(at now: TimeInterval) {
        accumulated = elapsed(at: now)
        startedAt = nil
    }
}
