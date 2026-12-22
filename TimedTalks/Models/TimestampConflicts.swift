import Foundation

/// The timestamps of a note that are out of order or duplicate.
///
/// Timestamps must strictly increase from top to bottom. The largest set that does counts as correct,
/// so that a single typo is the only conflict; of several such sets it is the one with the earliest
/// lines.
struct TimestampConflicts: Equatable, Sendable {
    /// Why a timestamp is wrong, with the closest correct one in that direction.
    enum Reason: Equatable, Sendable {
        case notLater(thanLine: Int, TalkTimestamp)
        case notEarlier(thanLine: Int, TalkTimestamp)
    }

    /// By the index of the line.
    let reasons: [Int: Reason]

    var isEmpty: Bool { reasons.isEmpty }

    /// - Parameter timestamps: The timestamp of each line, in document order.
    init(_ timestamps: [TalkTimestamp?]) {
        let all = timestamps.enumerated().compactMap { line, timestamp in timestamp.map { (line: line, value: $0) } }

        // The size of the largest increasing set that begins with each timestamp.
        var sizes = Array(repeating: 1, count: all.count)
        for index in all.indices.reversed() {
            for next in all.indices[(index + 1)...] where all[next].value > all[index].value {
                sizes[index] = max(sizes[index], sizes[next] + 1)
            }
        }

        // Taking the first that still leads to the largest set gives the earliest lines.
        var correct: [Int] = []
        var missing = sizes.max() ?? 0
        for index in all.indices where sizes[index] == missing {
            if let last = correct.last, all[index].value <= all[last].value { continue }
            correct.append(index)
            missing -= 1
        }

        var reasons: [Int: Reason] = [:]
        // The position in `correct` of the next correct timestamp.
        var next = 0
        for index in all.indices {
            if next < correct.count, correct[next] == index {
                next += 1
            } else if next > 0, all[correct[next - 1]].value >= all[index].value {
                let above = all[correct[next - 1]]
                reasons[all[index].line] = .notLater(thanLine: above.line, above.value)
            } else {
                // If it fitted between its neighbours, the set would not be the largest.
                let below = all[correct[next]]
                reasons[all[index].line] = .notEarlier(thanLine: below.line, below.value)
            }
        }
        self.reasons = reasons
    }
}

extension TimestampConflicts.Reason {
    /// As in "Not later than line 12 (4 min)". Lines are counted from 1.
    var message: String {
        switch self {
        case .notLater(let line, let timestamp): "Not later than line \(line + 1) (\(timestamp.label))"
        case .notEarlier(let line, let timestamp): "Not earlier than line \(line + 1) (\(timestamp.label))"
        }
    }
}
