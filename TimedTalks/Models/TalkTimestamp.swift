import Foundation

/// The planned time of a line, in whole minutes since the start of the talk.
struct TalkTimestamp: Hashable, Sendable {
    /// Never negative.
    let minutes: Int

    /// Check input from outside before: a negative number is a programming error.
    init(minutes: Int) {
        precondition(minutes >= 0, "Negative timestamp")
        self.minutes = minutes
    }

    var seconds: TimeInterval { TimeInterval(minutes) * 60 }
}

extension TalkTimestamp: Comparable {
    static func < (left: TalkTimestamp, right: TalkTimestamp) -> Bool { left.minutes < right.minutes }
}

/// Encoded as a bare integer.
extension TalkTimestamp: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let minutes = try container.decode(Int.self)
        guard minutes >= 0 else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Negative timestamp")
        }
        self.init(minutes: minutes)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(minutes)
    }
}
