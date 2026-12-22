import Foundation

/// The planned time of a line, in whole minutes since the start of the talk.
struct TalkTimestamp: Hashable, Sendable {
    /// Never negative.
    var minutes: Int

    var seconds: TimeInterval { TimeInterval(minutes) * 60 }
}

extension TalkTimestamp: Comparable {
    static func < (left: TalkTimestamp, right: TalkTimestamp) -> Bool { left.minutes < right.minutes }
}

/// Encoded as a bare integer.
extension TalkTimestamp: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        minutes = try container.decode(Int.self)
        guard minutes >= 0 else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Negative timestamp")
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(minutes)
    }
}
