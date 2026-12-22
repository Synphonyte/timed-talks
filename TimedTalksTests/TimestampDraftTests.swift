import Foundation
import Testing
@testable import TimedTalks

struct TimestampDraftTests {
    private func draft(_ minutes: [Int?], line: Int, text: String? = nil) -> TimestampDraft {
        var draft = TimestampDraft(lineIndex: line, timestamps: minutes.map { $0.map { TalkTimestamp(minutes: $0) } })
        if let text { draft.text = text }
        return draft
    }

    @Test func aNewTimestampStartsEmpty() {
        let new = draft([4, nil], line: 1)
        #expect(new.text == "")
        #expect(new.timestamp == nil)
        #expect(new.problem == nil)
        #expect(draft([4, nil], line: 0).text == "4")
    }

    @Test func onlyDigitsCanBeTyped() {
        for text in ["", "1", "1234"] { #expect(TimestampDraft.fieldText(changing: "7", to: text) == text) }
        for text in ["-", "7.", "1:30", "a", "1 2"] {
            #expect(TimestampDraft.fieldText(changing: "7", to: text) == "7")
        }
    }

    @Test func spacesDoNotStayInTheField() {
        #expect(TimestampDraft.fieldText(changing: "", to: " ") == "")
        #expect(TimestampDraft.fieldText(changing: "7", to: "7 ") == "7")
        #expect(TimestampDraft.fieldText(changing: "", to: " 12\n") == "12")
    }

    @Test func stepsAreOneMinute() {
        let existing = draft([4], line: 0)
        #expect(existing.timestamp(steppedBy: 1)?.minutes == 5)
        #expect(existing.timestamp(steppedBy: -1)?.minutes == 3)
        #expect(draft([0], line: 0).timestamp(steppedBy: -1) == nil)
        #expect(draft([nil], line: 0, text: "999").timestamp(steppedBy: 1) == nil)
        #expect(draft([nil], line: 0, text: "1000").timestamp(steppedBy: -1) == nil)
    }

    @Test func stepsFromAnEmptyFieldStartAtTheTimestampAbove() {
        #expect(draft([2, 4, nil, nil, 9], line: 3).timestamp(steppedBy: 1)?.minutes == 5)
        #expect(draft([nil, 9], line: 0).timestamp(steppedBy: 1)?.minutes == 1)
        #expect(draft([nil, 9], line: 0).timestamp(steppedBy: -1) == nil)
    }

    @Test func problemsAndConflictsAreExplained() {
        #expect(draft([nil], line: 0, text: "1000").problem == "At most 999 minutes")
        #expect(draft([2, nil, 9], line: 1, text: "5").conflict == nil)
        #expect(draft([2, nil, 9, 10], line: 1, text: "2").conflict == .notLater(thanLine: 0, TalkTimestamp(minutes: 2)))
        #expect(draft([2, nil, 9, 10], line: 1, text: "12").conflict == .notEarlier(thanLine: 2, TalkTimestamp(minutes: 9)))
    }
}
