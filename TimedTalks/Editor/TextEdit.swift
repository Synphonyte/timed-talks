import Foundation

/// One change of a text: a range of the old text and what it was replaced with.
struct TextEdit: Equatable, Sendable {
    /// UTF-16 offsets in the text before the edit.
    var range: Range<Int>
    var replacement: String
}

extension TextEdit {
    /// The edit a text storage reports after it was changed.
    init(text: NSString, editedRange: NSRange, changeInLength delta: Int) {
        range = editedRange.location..<(editedRange.location + editedRange.length - delta)
        replacement = text.substring(with: editedRange)
    }
}

/// The part of a text that was edited but not worked on yet. It moves along with later edits.
struct PendingRange: Equatable, Sendable {
    private(set) var range: Range<Int>?

    /// `editedRange` is the range after the edit, as a text storage reports it.
    mutating func add(editedRange: NSRange, changeInLength delta: Int) {
        let start = editedRange.location, newEnd = editedRange.location + editedRange.length
        guard let old = range else { range = start..<newEnd; return }
        let oldEnd = newEnd - delta
        let lower = old.lowerBound >= oldEnd ? old.lowerBound + delta : old.lowerBound
        let upper = old.upperBound >= oldEnd ? old.upperBound + delta : old.upperBound
        range = min(lower, start)..<max(upper, newEnd)
    }

    mutating func take() -> Range<Int>? {
        defer { range = nil }
        return range
    }
}

/// Finds line and paragraph breaks other than `\n`, which the app does not use.
enum LineBreaks {
    struct Replacement: Equatable, Sendable {
        var range: NSRange
        var text: String
    }

    /// What has to be replaced so that only `\n` ends a line, from back to front so that each range
    /// is still right after the replacements before it.
    static func normalization(of text: NSString, in range: Range<Int>) -> [Replacement] {
        (range.lowerBound..<min(range.upperBound, text.length)).reversed().compactMap { index in
            switch text.character(at: index) {
            case 0x0D where index + 1 < text.length && text.character(at: index + 1) == 0x0A:
                Replacement(range: NSRange(location: index, length: 1), text: "")
            case 0x0D, 0x85, 0x2028, 0x2029:
                Replacement(range: NSRange(location: index, length: 1), text: "\n")
            default:
                nil
            }
        }
    }

    /// Where a selection is once the replacements are made.
    static func selection(_ selection: NSRange, after replacements: [Replacement]) -> NSRange {
        func moved(_ offset: Int) -> Int {
            offset - replacements.count { $0.text.isEmpty && $0.range.location < offset }
        }
        let start = moved(selection.location)
        return NSRange(location: start, length: moved(selection.location + selection.length) - start)
    }
}
