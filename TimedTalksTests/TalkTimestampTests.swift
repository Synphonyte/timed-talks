import Foundation
import Testing
@testable import TimedTalks

struct TalkTimestampTests {
    @Test(arguments: [("0", 0), ("5", 5), ("007", 7), (" 12 ", 12), ("999", 999), ("٤٢", 42), ("१०", 10)])
    func wholeNumbersAreMinutes(input: String, minutes: Int) throws {
        #expect(try TalkTimestamp(input: input).minutes == minutes)
    }

    @Test(arguments: [
        ("", .empty), ("  ", .empty),
        ("-1", .notAWholeNumber), ("+1", .notAWholeNumber), ("0.5", .notAWholeNumber), ("1,5", .notAWholeNumber),
        ("1:30", .notAWholeNumber), ("5 min", .notAWholeNumber), ("1 2", .notAWholeNumber),
        ("½", .notAWholeNumber), ("四", .notAWholeNumber), ("99999x", .notAWholeNumber),
        ("1000", .tooLarge), ("99999999999999999999999999", .tooLarge),
    ] as [(String, TalkTimestamp.InputError)])
    func otherInputIsRejected(input: String, error: TalkTimestamp.InputError) {
        #expect(throws: error) { try TalkTimestamp(input: input) }
    }

    @Test func labels() {
        #expect(TalkTimestamp(minutes: 5).label.hasSuffix(" min"))
        #expect(TalkTimestamp(minutes: 1).spokenLabel == "1 minute")
        #expect(TalkTimestamp(minutes: 0).spokenLabel == "0 minutes")
    }

    @Test func laterTimestampsAreGreater() {
        #expect(TalkTimestamp(minutes: 9) < TalkTimestamp(minutes: 10))
        #expect(TalkTimestamp(minutes: 2).seconds == 120)
    }
}
