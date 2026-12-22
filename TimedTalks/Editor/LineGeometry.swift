#if os(iOS)
import UIKit

/// Reads row positions from TextKit 2. All position queries go through here.
///
/// Never access `layoutManager` of the text view: that silently switches it to TextKit 1.
@MainActor
enum LineGeometry {
    struct Measurement {
        var layout: RowLayout
        /// Lines without a row of their own; the layout contains a guessed one for each.
        var missingLines: [Int]
    }

    /// UTF-16 offsets at which the source lines begin.
    static func lineStarts(of text: String) -> [Int] {
        [0] + text.utf16.enumerated().filter { $0.element == 10 }.map { $0.offset + 1 }
    }

    /// Lays out the whole text and returns the position of every row, or `nil` without TextKit 2.
    static func measure(_ textView: UITextView, lineStarts: [Int]) -> Measurement? {
        guard let manager = textView.textLayoutManager else { return nil }
        manager.ensureLayout(for: manager.documentRange)

        // Always from top to bottom: positions read backwards from the end can be wrong.
        var rows: [VisualRow] = []
        manager.enumerateTextLayoutFragments(
            from: manager.documentRange.location, options: [.ensuresLayout, .ensuresExtraLineFragment]
        ) { fragment in
            rows += Self.rows(of: fragment, manager: manager, textView: textView, lineStarts: lineStarts)
            return true
        }

        rows.removeAll { $0.height <= 0 }
        let found = Set(rows.map(\.lineIndex))
        let missing = lineStarts.indices.filter { !found.contains($0) }
        for line in missing {
            let start = lineStarts[line]
            let index = rows.firstIndex { $0.lineIndex > line } ?? rows.count
            let top = index > 0 ? rows[index - 1].maxY : textView.textContainerInset.top
            // Not higher than the next row, so that the centers stay in order.
            let neighbours = [index - 1, index].filter(rows.indices.contains).map { rows[$0].height }
            let height = neighbours.min() ?? UIFont.systemFont(ofSize: UIFont.labelFontSize).lineHeight
            rows.insert(
                VisualRow(lineIndex: line, characters: start..<start, minY: top, maxY: top + height), at: index)
        }
        return Measurement(layout: RowLayout(rows: rows), missingLines: missing)
    }

    /// The rows of one paragraph in content space.
    static func rows(
        of fragment: NSTextLayoutFragment, manager: NSTextLayoutManager, textView: UITextView, lineStarts: [Int]
    ) -> [VisualRow] {
        let fragmentStart = manager.offset(
            from: manager.documentRange.location, to: fragment.rangeInElement.location)
        let textEnd = manager.offset(
            from: manager.documentRange.location, to: manager.documentRange.endLocation)
        let top = textView.textContainerInset.top + fragment.layoutFragmentFrame.minY

        return fragment.textLineFragments.map { row in
            let bounds = row.typographicBounds
            let characters: Range<Int>
            if row.characterRange.length == 0 {
                // The blank line after a final newline has no characters.
                characters = textEnd..<textEnd
            } else {
                let start = fragmentStart + row.characterRange.location
                characters = start..<(start + row.characterRange.length)
            }
            return VisualRow(
                lineIndex: (lineStarts.firstIndex { $0 > characters.lowerBound } ?? lineStarts.count) - 1,
                characters: characters, minY: top + bounds.minY, maxY: top + bounds.maxY)
        }
    }
}
#endif
