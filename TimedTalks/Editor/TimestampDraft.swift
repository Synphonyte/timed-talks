import Foundation

/// What is typed for the timestamp of one line, before it is saved.
struct TimestampDraft: Equatable, Sendable {
    let lineIndex: Int
    /// The timestamp the line has now.
    let existing: TalkTimestamp?
    var text: String

    private let timestamps: [TalkTimestamp?]

    /// - Parameter timestamps: The timestamp of each line of the note, in document order.
    init(lineIndex: Int, timestamps: [TalkTimestamp?]) {
        self.lineIndex = lineIndex
        self.timestamps = timestamps
        existing = timestamps[lineIndex]
        // Empty for a new one: the value of the line above would be a duplicate if saved unchanged.
        text = existing.map { String($0.minutes) } ?? ""
    }

    /// What the field shows after the user changed its text from `old` to `new`: only digits, or
    /// nothing. Spaces around a pasted number are removed, any other change is rejected.
    static func fieldText(changing old: String, to new: String) -> String {
        let text = new.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try TalkTimestamp(input: text)
        } catch .notAWholeNumber {
            return old
        } catch {
            // Empty or too large, which the user can still correct.
        }
        return text
    }

    /// `nil` as long as it cannot be saved.
    var timestamp: TalkTimestamp? { try? TalkTimestamp(input: text) }

    /// The value one or more minutes later or earlier, or `nil` if there is none.
    ///
    /// Without a number, counting starts at the closest timestamp above.
    func timestamp(steppedBy step: Int) -> TalkTimestamp? {
        let start: TalkTimestamp?
        do {
            start = try TalkTimestamp(input: text)
        } catch {
            guard error == .empty else { return nil }
            start = timestamps[..<lineIndex].last { $0 != nil } ?? nil
        }
        let minutes = (start?.minutes ?? 0) + step
        guard (0...TalkTimestamp.maximumInput).contains(minutes) else { return nil }
        return TalkTimestamp(minutes: minutes)
    }

    /// Why the text cannot be saved. There is nothing to say about an empty field.
    var problem: String? {
        do {
            _ = try TalkTimestamp(input: text)
            return nil
        } catch {
            return switch error {
            case .empty: nil
            case .notAWholeNumber: "Whole minutes only"
            case .tooLarge: "At most \(TalkTimestamp.maximumInput) minutes"
            }
        }
    }

    /// What is wrong with the order if this is saved, which is allowed.
    var conflict: TimestampConflicts.Reason? {
        guard let timestamp else { return nil }
        var timestamps = timestamps
        timestamps[lineIndex] = timestamp
        return TimestampConflicts(timestamps).reasons[lineIndex]
    }
}
