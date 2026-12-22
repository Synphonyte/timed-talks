import Foundation
import Testing
@testable import TimedTalks

struct TimestampConflictsTests {
    private func conflicts(_ minutes: [Int?]) -> TimestampConflicts {
        TimestampConflicts(minutes.map { $0.map { TalkTimestamp(minutes: $0) } })
    }

    private func notLater(_ line: Int, _ minutes: Int) -> TimestampConflicts.Reason {
        .notLater(thanLine: line, TalkTimestamp(minutes: minutes))
    }

    private func notEarlier(_ line: Int, _ minutes: Int) -> TimestampConflicts.Reason {
        .notEarlier(thanLine: line, TalkTimestamp(minutes: minutes))
    }

    @Test(arguments: [[], [nil, nil], [3], [0, nil, 1, 2, nil, 10]] as [[Int?]])
    func increasingTimestampsAreCorrect(minutes: [Int?]) {
        #expect(conflicts(minutes).isEmpty)
    }

    @Test func aTypoIsTheOnlyConflict() {
        #expect(conflicts([2, nil, 4, 1, 6]).reasons == [3: notLater(2, 4)])
        #expect(conflicts([2, 50, nil, 4, 6]).reasons == [1: notEarlier(3, 4)])
        #expect(conflicts([20, 2, 4]).reasons == [0: notEarlier(1, 2)])
    }

    @Test func theLowerDuplicateIsMarked() {
        #expect(conflicts([1, 3, 3, 5]).reasons == [2: notLater(1, 3)])
        #expect(conflicts([3, 3]).reasons == [1: notLater(0, 3)])
    }

    @Test func ofEquallyLargeSetsTheEarliestCounts() {
        #expect(conflicts([2, 3, 1, 2]).reasons == [2: notLater(1, 3), 3: notLater(1, 3)])
        #expect(conflicts([5, 1]).reasons == [1: notLater(0, 5)])
    }

    @Test func messagesCountLinesFromOne() {
        #expect(notLater(11, 4).message == "Not later than line 12 (4 min)")
        #expect(notEarlier(19, 9).message == "Not earlier than line 20 (9 min)")
    }

    /// Compared with trying out all sets.
    @Test(arguments: 0..<50)
    func theLargestSetIsFound(seed: UInt64) {
        var random = SeededGenerator(seed: seed)
        let minutes: [Int?] = (0..<9).map { _ in random.next() % 4 == 0 ? nil : Int(random.next() % 7) }
        let lines = minutes.indices.filter { minutes[$0] != nil }
        var best: [Int] = []
        for mask in 0..<(1 << lines.count) {
            let set = lines.indices.filter { mask & (1 << $0) != 0 }.map { lines[$0] }
            let values = set.map { minutes[$0]! }
            guard zip(values, values.dropFirst()).allSatisfy({ $0 < $1 }) else { continue }
            if set.count > best.count || (set.count == best.count && set.lexicographicallyPrecedes(best)) { best = set }
        }
        let reasons = conflicts(minutes).reasons
        #expect(Set(reasons.keys) == Set(lines).subtracting(best))
        for (line, reason) in reasons {
            switch reason {
            case .notLater(let other, let timestamp):
                #expect(other == best.last { $0 < line })
                #expect(timestamp.minutes == minutes[other] && timestamp.minutes >= minutes[line]!)
            case .notEarlier(let other, let timestamp):
                #expect(other == best.first { $0 > line })
                #expect(timestamp.minutes == minutes[other] && timestamp.minutes <= minutes[line]!)
            }
        }
    }
}
