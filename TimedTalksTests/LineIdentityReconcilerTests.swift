import Foundation
import Testing
@testable import TimedTalks

/// Lines are written as in "Intro@5", where 5 is the timestamp, and separated by "|".
struct LineIdentityReconcilerTests {
    // MARK: - Typing and Return

    @Test func typingKeepsTheLine() {
        var editor = Editor("one@1|two@2")
        let ids = editor.ids
        editor.replace("two", with: "2")
        editor.insert("x", at: 0)
        editor.replace("2", with: "")
        #expect(editor.state == "xone@1|@2")
        #expect(editor.ids == ids)
    }

    @Test(arguments: [
        // In the middle and at the end, the first part keeps the timestamp.
        ("one two@1", 4, "one @1|two", 0),
        ("one@1", 3, "one@1|", 0),
        // At the start, the text keeps it.
        ("one@1", 0, "|one@1", 1),
        ("a|one@1|b", 2, "a||one@1|b", 2),
        // A blank line stays above.
        ("@1", 0, "@1|", 0),
    ])
    func returnSplitsALine(before: String, offset: Int, after: String, sameLine: Int) {
        var editor = Editor(before)
        let id = editor.line(before.hasPrefix("a|") ? 1 : 0).id
        editor.insert("\n", at: offset)
        #expect(editor.state == after)
        #expect(editor.line(sameLine).id == id)
        editor.undo()
        #expect(editor.state == before)
    }

    // MARK: - Joining and deleting

    @Test(arguments: [
        ("one@1|two@2", "\n", "", "onetwo@1", 0),
        ("one|two@2", "\n", "", "onetwo@2", 0),
        ("one@1|two", "\n", "", "onetwo@1", 0),
        // Blank lines hand their timestamp over.
        ("@1|two", "\n", "", "two@1", 1),
        ("@1|two@2", "\n", "", "two@2", 1),
        ("@1|two@2", "\ntwo", "two", "two@2", 1),
        ("one|@2", "one\n", "one", "one@2", 0),
        ("one@1|@2", "one\n", "one", "one@1", 0),
        ("|@2", "\n", "", "@2", 0),
        ("one|@2|three", "\n\n", "", "onethree@2", 0),
        // Whole lines are removed with their timestamp.
        ("one@1|two", "one\n", "", "two", 1),
        ("one@1|two@2", "one\n", "", "two@2", 1),
        ("one@1|two@2", "\ntwo", "", "one@1", 0),
        ("one@1|@2|x", "one\n", "", "@2|x", 1),
        ("one@1||x", "one\n", "", "|x", 1),
        ("one|two@2|three", "e\ntwo\nth", "", "onree", 0),
        // Part of a line survives.
        ("one@1|two@2", "one\nt", "x", "xwo@2", 1),
        ("one@1|two@2", "e\ntwo", "x", "onx@1", 0),
        ("one@1|two@2|three@3", "ne\ntwo\nth", "x\ny\nz", "ox@1|y|zree@3", 0),
        ("one@1|two@2", "one\nt", "x\ny", "x|ywo@2", nil),
        // No text survives.
        ("one@1|two@2", "one\ntwo", "", "@1", 0),
        ("one@1|two@2", "one\ntwo", "x", "x@1", 0),
        ("one@1|two@2", "one\ntwo", "x\ny", "x@1|y", 0),
    ] as [(String, String, String, String, Int?)])
    func replacingAcrossLines(before: String, old: String, new: String, after: String, firstLine: Int?) {
        var editor = Editor(before)
        let ids = editor.ids
        editor.replace(old, with: new)
        #expect(editor.state == after)
        #expect(ids.firstIndex(of: editor.line(0).id) == firstLine)
        editor.undo()
        #expect(editor.state == before)
        #expect(editor.ids == ids)
        editor.redo()
        #expect(editor.state == after)
    }

    // MARK: - Rewritten text

    @Test func rewrittenLinesKeepTheirTimestamps() {
        var editor = Editor("Intro@0|Helo and wellcome to my talk@1||The frist habit is simple@5|End@9")
        editor.replace(editor.text, with: "Intro\nHello and welcome to my talk\n\nThe first habit is simple\nEnd")
        #expect(editor.state == "Intro@0|Hello and welcome to my talk@1||The first habit is simple@5|End@9")
    }

    @Test func aLineAddedToRewrittenTextIsNew() {
        var editor = Editor("one@1|two@2|three@3")
        editor.replace(editor.text, with: "zero\none\ntwo\nthree")
        #expect(editor.state == "zero|one@1|two@2|three@3")
    }

    // MARK: - Cut and paste

    @Test func cutLinesTakeTheirTimestampsAlong() {
        var editor = Editor("one@1|two@2|three@3|four@4")
        let ids = editor.ids
        editor.replace("two\nthree\n", with: "")
        #expect(editor.state == "one@1|four@4")
        editor.insert("two\nthree\n", at: 0)
        #expect(editor.state == "two@2|three@3|one@1|four@4")
        #expect(editor.ids == [ids[1], ids[2], ids[0], ids[3]])
        // The second time it is a copy.
        editor.insert("\ntwo", at: editor.length)
        #expect(editor.state == "two@2|three@3|one@1|four@4|two")
    }

    @Test func cutLinesCanBePastedAtABlankLine() {
        var editor = Editor("one@1|two@2||@4")
        editor.replace("one\n", with: "")
        editor.insert("one\n", at: 4)
        #expect(editor.state == "two@2|one@1||@4")
        editor.replace("two\n", with: "")
        editor.insert("two\n", at: editor.length)
        #expect(editor.state == "one@1||two@2|@4")
    }

    @Test func copiedLinesHaveNoTimestamp() {
        var editor = Editor("one@1|two@2")
        editor.insert("one\n", at: 4)
        #expect(editor.state == "one@1|one|two@2")
    }

    @Test func equalLinesAreToldApartByTheirNeighbours() {
        var editor = Editor("a|Pause@1|b|Pause@2|c|end")
        editor.replace("a\nPause\nb\nPause\nc\n", with: "")
        editor.insert("\nb\nPause\nc", at: 3)
        #expect(editor.state == "end|b|Pause@2|c")
    }

    @Test func pastingAfterUndoingAPasteWorks() {
        var editor = Editor("one@1|two|three")
        editor.replace("one\n", with: "")
        editor.insert("one\n", at: 4)
        editor.undo()
        #expect(editor.state == "two|three")
        editor.insert("\none", at: editor.length)
        #expect(editor.state == "two|three|one@1")
    }

    @Test func undoingACutDoesNotDuplicateIt() {
        var editor = Editor("one@1|two")
        editor.replace("one\n", with: "")
        editor.undo()
        editor.insert("\none", at: editor.length)
        #expect(editor.state == "one@1|two|one")
    }

    // MARK: - Undo

    /// The system groups deleting several characters into one step.
    @Test func severalEditsAreUndoneAtOnce() {
        var editor = Editor("x|abc@5")
        for _ in 0..<4 { editor.replace(String(editor.text.suffix(1)), with: "", last: true) }
        #expect(editor.state == "x@5")
        editor.undo(steps: 4)
        #expect(editor.state == "x|abc@5")
        editor.redo(steps: 4)
        #expect(editor.state == "x@5")
    }

    // MARK: - Undo of timestamps

    @Test func timestampsAreUndoneInOrderWithTheText() {
        var editor = Editor("one|two@2")
        editor.insert("x", at: 0)
        editor.setTimestamp(1, ofLine: 0)
        editor.insert("y", at: 0)
        editor.setTimestamp(nil, ofLine: 1)
        editor.setTimestamp(3, ofLine: 0)
        let states = ["yxone@3|two", "yxone@1|two", "yxone@1|two@2", "xone@1|two@2", "xone|two@2", "one|two@2"]
        #expect(editor.state == states[0])
        for _ in 0..<2 {
            for state in states.dropFirst() {
                editor.undo()
                #expect(editor.state == state)
            }
            for state in states.reversed().dropFirst() {
                editor.redo()
                #expect(editor.state == state)
            }
        }
    }

    @Test func undoingAnEditKeepsATimestampSetBefore() {
        var editor = Editor("one|two")
        editor.setTimestamp(1, ofLine: 0)
        editor.replace("one\ntwo", with: "")
        editor.undo()
        #expect(editor.state == "one@1|two")
        editor.undo()
        #expect(editor.state == "one|two")
    }

    /// The timestamp stays with its line when lines are added above.
    @Test func aTimestampIsUndoneOnItsLine() {
        var editor = Editor("one|two")
        editor.setTimestamp(5, ofLine: 1)
        editor.insert("new\n", at: 0)
        editor.undo(steps: 1)
        editor.undo(steps: 1)
        #expect(editor.state == "one|two")
        editor.redo()
        #expect(editor.state == "one|two@5")
    }

    /// Text views may join text typed before and after the change into one step.
    @Test func anUndoOutOfOrderStillEndsAtTheStart() {
        var lines = [NoteLine(text: "a")]
        var reconciler = LineIdentityReconciler()
        reconciler.update(&lines, with: TextEdit(range: 1..<1, replacement: "b"), to: "ab")
        let change = reconciler.setTimestamp(TalkTimestamp(minutes: 5), of: lines[0].id, in: &lines)!
        reconciler.update(&lines, with: TextEdit(range: 2..<2, replacement: "c"), to: "abc")
        reconciler.revert(change, in: &lines, origin: .undo)
        #expect(Editor.describe(lines) == "abc")
        reconciler.update(&lines, with: TextEdit(range: 1..<3, replacement: ""), to: "a", origin: .undo)
        #expect(Editor.describe(lines) == "a")
        reconciler.update(&lines, with: TextEdit(range: 1..<1, replacement: "bc"), to: "abc", origin: .redo)
        reconciler.revert(change, in: &lines, origin: .redo)
        #expect(Editor.describe(lines) == "abc@5")
    }

    @Test func settingTheSameTimestampIsNoChange() {
        var lines = [NoteLine(text: "a", timestamp: TalkTimestamp(minutes: 5))]
        var reconciler = LineIdentityReconciler()
        #expect(reconciler.setTimestamp(TalkTimestamp(minutes: 5), of: lines[0].id, in: &lines) == nil)
        #expect(reconciler.setTimestamp(nil, of: UUID(), in: &lines) == nil)
    }

    // MARK: - Line breaks

    @Test func otherLineBreaksAreReplacedByASecondEdit() {
        var editor = Editor("one@1|two@2")
        editor.insert("a\r\nb\u{2028}c\u{2029}d\re\u{85}", at: 1)
        editor.normalizeLineBreaks()
        #expect(editor.state == "oa@1|b|c|d|e|ne|two@2")
        editor.undo(steps: 5)
        editor.undo()
        #expect(editor.state == "one@1|two@2")
        editor.redo(steps: 6)
        #expect(editor.state == "oa@1|b|c|d|e|ne|two@2")
    }

    @Test func otherLineBreaksDoNotSplitALineOnTheirOwn() {
        var editor = Editor("one@1")
        editor.insert("\r\u{2028}", at: 1)
        #expect(editor.lines.count == 1)
        editor.insert("\r\n", at: 0)
        #expect(editor.lines.count == 2)
    }

    // MARK: - Safety net

    @Test(arguments: [
        ("one@1|two@2|three@3", "one\ntwo\nnew\nthree", "one@1|two@2|new|three@3"),
        ("one@1|two@2|three@3", "one\nthree", "one@1|three@3"),
        ("one@1|two@2|three@3", "one\n2\nthree", "one@1|2@2|three@3"),
        ("one@1|two@2", "", "@1"),
        ("abc@1|abd@2", "abd", "abd@2"),
    ])
    func aWrongEditIsNotTrusted(before: String, text: String, after: String) {
        for range in [0..<0, 0..<1, 500..<600, 2..<5] {
            var lines = Editor(before).lines
            var reconciler = LineIdentityReconciler()
            reconciler.update(&lines, with: TextEdit(range: range, replacement: "wrong"), to: text)
            #expect(Editor.describe(lines) == after)
        }
    }

    // "é" as one character and as "e" with an accent are equal strings of different length.
    @Test func equalStringsOfDifferentLengthAreToldApart() {
        var editor = Editor("caf\u{E9}@1|two@2")
        editor.replace("\u{E9}", with: "e\u{301}")
        #expect(editor.lines[0].text.utf16.count == 5)
        editor.replace("two", with: "x")
        #expect(editor.state.hasSuffix("|x@2"))
    }

    // MARK: - Random edits

    /// After any edits the lines have the text of the editor and unique IDs, no timestamp appears
    /// twice, lines outside of the edit are untouched, and undo and redo restore everything.
    @Test(arguments: 0..<40)
    func randomEdits(seed: UInt64) {
        var random = SeededGenerator(seed: seed)
        let pieces = ["a", "b", "ab", "", "\n", "\n", "\n\n", "a\n", "\nb", "a\nb\n", "é", "👩‍🚀", "\r\n", "\u{2028}", "word one two"]
        var editor = Editor((1...12).map { random.next() % 3 == 0 ? "@\($0)" : "line \($0 % 4)\(random.next() % 2 == 0 ? "@\($0)" : "")" }
            .joined(separator: "|"))
        let original = editor.lines
        var clipboard = ""
        for round in 0..<150 {
            if random.next() % 4 == 0 {
                editor.setTimestamp(
                    random.next() % 3 == 0 ? nil : 100 + round, ofLine: Int(random.next() % UInt64(editor.lines.count)))
            }
            let before = editor.lines
            let offset = Int(random.next() % UInt64(editor.length + 1))
            let length = Int(random.next() % 4 == 0 ? random.next() % 30 : random.next() % 3)
            let start = editor.characterStart(offset), end = editor.characterStart(min(editor.length, offset + length))
            var replacement = pieces[Int(random.next() % UInt64(pieces.count))]
            if random.next() % 5 == 0 { replacement = clipboard }
            clipboard = Editor.substring(start..<end, of: editor.text)
            let textBefore = editor.text
            editor.edit(start..<end, with: replacement)

            #expect(Set(editor.ids).count == editor.lines.count)
            let used = editor.lines.compactMap(\.timestamp)
            #expect(Set(used).count == used.count)
            // Lines that the edit does not touch.
            let firstTouched = textBefore.utf16.prefix(start).count { $0 == 10 }
            #expect(editor.lines.prefix(firstTouched) == before.prefix(firstTouched))
        }
        let final = editor.lines
        while editor.canUndo {
            let steps = min(editor.undoCount, 1 + Int(random.next() % 3))
            editor.undo(steps: steps)
        }
        #expect(editor.lines == original)
        while editor.canRedo { editor.redo(steps: min(editor.redoCount, 1 + Int(random.next() % 3))) }
        #expect(editor.lines == final)
    }
}

// MARK: - Helpers

/// A text with its lines, edited as by a text view.
private struct Editor {
    private(set) var text: String
    private(set) var lines: [NoteLine]
    private var reconciler = LineIdentityReconciler()
    private enum Change {
        case text(TextEdit)
        case timestamp(LineIdentityReconciler.TimestampChange)
    }

    /// What has to be done to undo or redo.
    private var undoEdits: [Change] = []
    private var redoEdits: [Change] = []

    init(_ description: String) {
        lines = description.components(separatedBy: "|").map {
            let parts = $0.components(separatedBy: "@")
            return NoteLine(text: parts[0], timestamp: parts.count > 1 ? TalkTimestamp(minutes: Int(parts[1])!) : nil)
        }
        text = lines.map(\.text).joined(separator: "\n")
    }

    static func describe(_ lines: [NoteLine]) -> String {
        lines.map { $0.text + ($0.timestamp.map { "@\($0.minutes)" } ?? "") }.joined(separator: "|")
    }

    var state: String { Self.describe(lines) }
    var ids: [UUID] { lines.map(\.id) }
    var length: Int { text.utf16.count }
    var undoCount: Int { undoEdits.count }
    var redoCount: Int { redoEdits.count }
    var canUndo: Bool { !undoEdits.isEmpty }
    var canRedo: Bool { !redoEdits.isEmpty }

    func line(_ index: Int) -> NoteLine { lines[index] }

    /// Text views never cut a character in half.
    func characterStart(_ offset: Int) -> Int {
        UTF16.isTrailSurrogate(Array(text.utf16 + [0])[offset]) ? offset - 1 : offset
    }

    mutating func insert(_ string: String, at offset: Int) { edit(offset..<offset, with: string) }

    mutating func replace(_ old: String, with new: String, last: Bool = false) {
        let range = (text as NSString).range(of: old, options: last ? .backwards : [])
        edit(range.location..<(range.location + range.length), with: new)
    }

    mutating func edit(_ range: Range<Int>, with replacement: String) {
        undoEdits.append(.text(change(range, to: replacement, origin: .edit)))
        redoEdits = []
    }

    mutating func setTimestamp(_ minutes: Int?, ofLine index: Int) {
        let timestamp = minutes.map { TalkTimestamp(minutes: $0) }
        guard let change = reconciler.setTimestamp(timestamp, of: lines[index].id, in: &lines) else { return }
        undoEdits.append(.timestamp(change))
        redoEdits = []
    }

    /// Reverts several edits, which the text view reports as one if only text was edited.
    mutating func undo(steps: Int = 1) { revert(steps, from: \.undoEdits, to: \.redoEdits, origin: .undo) }
    mutating func redo(steps: Int = 1) { revert(steps, from: \.redoEdits, to: \.undoEdits, origin: .redo) }

    mutating func normalizeLineBreaks() {
        for replacement in LineBreaks.normalization(of: text as NSString, in: 0..<length) {
            let range = replacement.range
            edit(range.location..<(range.location + range.length), with: replacement.text)
        }
    }

    private mutating func revert(
        _ steps: Int, from source: WritableKeyPath<Editor, [Change]>, to target: WritableKeyPath<Editor, [Change]>,
        origin: LineIdentityReconciler.Origin
    ) {
        var new = text
        var hasEdits = false
        for _ in 0..<steps {
            switch self[keyPath: source].removeLast() {
            case .text(let edit):
                self[keyPath: target].append(.text(Self.inverse(of: edit, in: new)))
                new = Self.apply(edit, to: new)
                hasEdits = true
            case .timestamp(let change):
                if hasEdits { revertText(to: new, origin: origin) }
                hasEdits = false
                self[keyPath: target].append(.timestamp(change))
                reconciler.revert(change, in: &lines, origin: origin)
            }
        }
        if hasEdits { revertText(to: new, origin: origin) }
    }

    private mutating func revertText(to new: String, origin: LineIdentityReconciler.Origin) {
        let old = text
        // One edit from the first to the last difference.
        let a = Array(old.utf16), b = Array(new.utf16)
        let head = zip(a, b).prefix { $0 == $1 }.count
        let tail = zip(a.dropFirst(head).reversed(), b.dropFirst(head).reversed()).prefix { $0 == $1 }.count
        update(TextEdit(
            range: head..<(a.count - tail), replacement: String(decoding: b[head..<(b.count - tail)], as: UTF16.self)),
            to: new, origin: origin)
    }

    private mutating func change(
        _ range: Range<Int>, to replacement: String, origin: LineIdentityReconciler.Origin
    ) -> TextEdit {
        let edit = TextEdit(range: range, replacement: replacement)
        let inverse = Self.inverse(of: edit, in: text)
        update(edit, to: Self.apply(edit, to: text), origin: origin)
        return inverse
    }

    private mutating func update(_ edit: TextEdit, to new: String, origin: LineIdentityReconciler.Origin) {
        text = new
        reconciler.update(&lines, with: edit, to: text, origin: origin)
        #expect(Array(lines.map(\.text).joined(separator: "\n").utf16) == Array(text.utf16))
    }

    private static func apply(_ edit: TextEdit, to text: String) -> String {
        var characters = Array(text.utf16)
        characters.replaceSubrange(edit.range, with: edit.replacement.utf16)
        return String(decoding: characters, as: UTF16.self)
    }

    static func substring(_ range: Range<Int>, of text: String) -> String {
        String(decoding: Array(text.utf16)[range], as: UTF16.self)
    }

    private static func inverse(of edit: TextEdit, in text: String) -> TextEdit {
        TextEdit(
            range: edit.range.lowerBound..<(edit.range.lowerBound + edit.replacement.utf16.count),
            replacement: substring(edit.range, of: text))
    }
}
