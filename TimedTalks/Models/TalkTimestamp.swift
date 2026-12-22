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

// MARK: - Display and input

extension TalkTimestamp {
    /// The largest number that can be typed. It fits next to the text and is far longer than a talk.
    static let maximumInput = 999

    enum InputError: Error, Equatable {
        case empty
        case notAWholeNumber
        case tooLarge
    }

    /// Reads what the user typed: digits only, of any script, which always mean minutes.
    init(input: String) throws(InputError) {
        let input = input.trimmingCharacters(in: .whitespaces)
        guard !input.isEmpty else { throw .empty }
        var minutes = 0
        for character in input {
            guard let digit = character.decimalDigit else { throw .notAWholeNumber }
            // Keeps the number small, but looks at all characters.
            minutes = min(minutes * 10 + digit, Self.maximumInput + 1)
        }
        guard minutes <= Self.maximumInput else { throw .tooLarge }
        self.init(minutes: minutes)
    }

    /// As in "5 min".
    var label: String { "\(minutes.formatted(.number.grouping(.never))) min" }

    /// As in "5 minutes", to be read aloud.
    var spokenLabel: String { minutes == 1 ? "1 minute" : "\(minutes) minutes" }
}

private extension Character {
    /// Leaves out other characters with a value, such as "½" and "四".
    var decimalDigit: Int? {
        guard unicodeScalars.count == 1, unicodeScalars.first?.properties.numericType == .decimal else { return nil }
        return wholeNumberValue
    }
}
