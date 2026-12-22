import Foundation

/// Styles Markdown source line by line. Only attributes are changed, never characters.
struct MarkdownStyler {
    /// The attributes for a part of a line. They must always have the same keys, since the
    /// attributes of an earlier style are only overwritten.
    var attributes: (MarkdownLine.Block, MarkdownLine.InlineStyle) -> [NSAttributedString.Key: Any]

    /// Marks each line with the code block it begins in. That tells where restyling can stop, and
    /// moves along with the text by itself.
    static let openFence = NSAttributedString.Key("TimedTalksOpenFence")

    func style(_ text: NSMutableAttributedString) {
        style(text, edited: 0..<text.length, isNew: true)
    }

    /// Restyles the lines that contain the edited range, and those below that are now inside or
    /// outside of a code block because of it.
    func style(_ text: NSMutableAttributedString, edited: Range<Int>) {
        style(text, edited: edited, isNew: false)
    }

    private func style(_ text: NSMutableAttributedString, edited: Range<Int>, isNew: Bool) {
        let string = text.mutableString
        var line = string.lineAtNewlines(containing: min(edited.lowerBound, string.length))
        var fence = isNew ? .none : openFence(at: line.location, in: text)

        text.beginEditing()
        defer { text.endEditing() }
        while true {
            let content = MarkdownLine(string.lineText(line), in: fence)
            for run in content.runs {
                text.addAttributes(
                    attributes(content.block, run.style),
                    range: NSRange(location: line.location + run.range.lowerBound, length: run.range.count))
            }
            let end = line.location + line.length
            if string.endsWithNewline(line) {
                text.addAttributes(attributes(content.block, []), range: NSRange(location: end - 1, length: 1))
            }
            text.addAttribute(Self.openFence, value: fence.rawValue, range: line)

            fence = content.openFence
            guard end < string.length else { return }
            // The line behind an inserted line break begins right at the end of the edited range.
            if end > edited.upperBound, storedFence(at: end, in: text) == fence { return }
            line = string.lineAtNewlines(containing: end)
        }
    }

    /// The attributes for text typed into a blank line, or `nil` if the line is not blank.
    func attributesOfBlankLine(at location: Int, in text: NSAttributedString) -> [NSAttributedString.Key: Any]? {
        let line = (text.string as NSString).lineAtNewlines(containing: location)
        guard (text.string as NSString).lineText(line).isEmpty else { return nil }
        return attributes(openFence(at: line.location, in: text) == .none ? .text : .code, [])
    }

    private func storedFence(at location: Int, in text: NSAttributedString) -> OpenFence? {
        (text.attribute(Self.openFence, at: location, effectiveRange: nil) as? Int).map(OpenFence.init)
    }

    /// The code block that is open at the beginning of a line, from the line above.
    private func openFence(at lineStart: Int, in text: NSAttributedString) -> OpenFence {
        guard lineStart > 0 else { return .none }
        let string = text.string as NSString
        let above = string.lineAtNewlines(containing: lineStart - 1)
        return MarkdownLine(string.lineText(above), in: storedFence(at: above.location, in: text) ?? .none).openFence
    }
}

private extension NSString {
    func endsWithNewline(_ line: NSRange) -> Bool {
        line.length > 0 && character(at: line.location + line.length - 1) == 0x0A
    }

    /// The line including its `\n`. Unlike `lineRange(for:)` it knows no other line breaks. The end
    /// of the text belongs to the last line.
    func lineAtNewlines(containing location: Int) -> NSRange {
        let before = range(of: "\n", options: [.backwards, .literal], range: NSRange(location: 0, length: location))
        let start = before.location == NSNotFound ? 0 : before.location + 1
        let after = range(of: "\n", options: .literal, range: NSRange(location: location, length: length - location))
        let end = after.location == NSNotFound ? length : after.location + 1
        return NSRange(location: start, length: end - start)
    }

    func lineText(_ line: NSRange) -> String {
        substring(with: NSRange(location: line.location, length: line.length - (endsWithNewline(line) ? 1 : 0)))
    }
}
