import Foundation
import Testing
@testable import TimedTalks

struct NoteTests {
    private func note(_ text: String) -> Note {
        Note(lines: [NoteLine(text: text)])
    }

    // MARK: - Lines

    @Test func aNoteAlwaysHasALine() {
        #expect(Note().lines.count == 1)
        #expect(Note().isBlank)
        #expect(note("a\n").lines.map(\.text) == ["a", ""])
        #expect(note("a\n").markdown == "a\n")
    }

    @Test func everyLineBreakBecomesANewline() {
        #expect("a\r\nb\rc\u{85}d\u{2028}e\u{2029}f\n\ng".sourceLines == ["a", "b", "c", "d", "e", "f", "", "g"])
        #expect("\r\r\n\n".sourceLines == ["", "", "", ""])
    }

    @Test func aLineWithLineBreaksIsSplit() {
        let line = NoteLine(text: "a\u{2028}b", timestamp: TalkTimestamp(minutes: 2))
        let lines = Note(lines: [line]).lines
        #expect(lines.map(\.text) == ["a", "b"])
        #expect(lines[0].id == line.id)
        #expect(lines.map(\.timestamp) == [TalkTimestamp(minutes: 2), nil])
    }

    @Test func aTimestampAloneIsNotBlank() {
        #expect(!Note(lines: [NoteLine(timestamp: TalkTimestamp(minutes: 0))]).isBlank)
    }

    @Test(arguments: [
        ("a\nb\nc", "a\nb\nc", [0, 1, 2]),
        ("a\nb\nc", "a\nbx\nc", [0, 1, 2]),
        ("a\nb\nc", "a\nnew\nb\nc", [0, nil, 1, 2]),
        ("a\nb\nc", "a\nc", [0, 2]),
        ("a\na", "a\na\na", [0, 1, nil]),
        ("a\nb", "", [0]),
    ] as [(String, String, [Int?])])
    func replacingTextKeepsLines(old: String, new: String, kept: [Int?]) {
        var note = note(old)
        let ids = note.lines.map(\.id)
        note.replaceText(with: new)
        #expect(note.markdown == new)
        #expect(note.lines.map { ids.firstIndex(of: $0.id) } == kept)
        #expect(Set(note.lines.map(\.id)).count == note.lines.count)
    }

    // MARK: - Title and preview

    @Test(arguments: [
        ("", "New Note"),
        ("  \n\n", "New Note"),
        ("\n# Why talks run late\nText", "Why talks run late"),
        ("---\n```\n#\ntext", "text"),
        ("> - **Bold** and *italic*, ~~gone~~ `code`", "Bold and italic, gone code"),
        ("1. [Link](https://example.com) ![image](a.png)", "Link image"),
        ("snake_case_name and _this_ and __that__", "snake_case_name and this and that"),
        ("2 * 3 * 4", "2 * 3 * 4"),
        ("#hashtag", "#hashtag"),
        ("-5 degrees", "-5 degrees"),
    ])
    func title(text: String, title: String) {
        #expect(note(text).title == title)
    }

    @Test func previewFollowsTheTitle() {
        let note = Note(lines: [
            NoteLine(), NoteLine(text: "# Title", timestamp: TalkTimestamp(minutes: 5)), NoteLine(),
            NoteLine(text: "- one", timestamp: TalkTimestamp(minutes: 7)), NoteLine(text: "two"),
        ])
        #expect(note.preview == "one two")
        #expect(Note().preview == "")
    }

    @Test func longTextIsTruncated() {
        let long = note(String(repeating: "word ", count: 5000) + "\n" + String(repeating: "x", count: 5000))
        #expect(long.title.count == 80)
        #expect(long.preview.count == 120)
    }

    // MARK: - Storage format

    @Test func linesRoundTrip() throws {
        let lines = [NoteLine(text: "# Intro 👩‍🚀"), NoteLine(text: "Say hello", timestamp: TalkTimestamp(minutes: 1))]
        #expect(try StoredLines.decode(StoredLines.encode(lines)) == lines)
    }

    @Test func timestampsAreStoredAsIntegers() throws {
        let data = try StoredLines.encode([NoteLine(text: "a", timestamp: TalkTimestamp(minutes: 7))])
        #expect(String(decoding: data, as: UTF8.self).contains("\"timestamp\":7"))
    }

    // Exit tests are not available on iOS.
    #if !os(iOS)
    @Test func negativeTimestampsCannotBeCreated() async {
        await #expect(processExitsWith: .failure) { _ = TalkTimestamp(minutes: -1) }
        await #expect(processExitsWith: .success) { _ = TalkTimestamp(minutes: 0) }
    }
    #endif

    @Test func theDocumentedFormatIsRead() throws {
        let json = """
            {"schemaVersion": 1, "lines": [
              {"id": "7E0A6E0B-7C3B-4C0F-9C39-0A6D1C1F0001", "text": "# Intro", "timestamp": null},
              {"id": "7E0A6E0B-7C3B-4C0F-9C39-0A6D1C1F0002", "text": "Say hello", "timestamp": 1},
              {"id": "7E0A6E0B-7C3B-4C0F-9C39-0A6D1C1F0003", "text": ""}]}
            """
        let lines = try StoredLines.decode(Data(json.utf8))
        #expect(lines.map(\.timestamp?.minutes) == [nil, 1, nil])
    }

    @Test(arguments: [
        "", "{}", #"{"schemaVersion": 2, "lines": []}"#, #"{"schemaVersion": 1}"#,
        #"{"schemaVersion": 1, "lines": [{"id": "7E0A6E0B-7C3B-4C0F-9C39-0A6D1C1F0001", "text": "a", "timestamp": -1}]}"#,
    ])
    func unreadableLinesAreRefused(json: String) {
        #expect(throws: (any Error).self) { try StoredLines.decode(Data(json.utf8)) }
    }
}
