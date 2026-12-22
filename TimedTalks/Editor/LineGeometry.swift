#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Reads row positions from TextKit 2. All position queries go through here.
///
/// Never access `layoutManager` of the text view: that silently switches it to TextKit 1.
@MainActor
enum LineGeometry {
    /// UTF-16 offsets at which the source lines begin.
    static func lineStarts(of text: String) -> [Int] {
        [0] + text.utf16.enumerated().filter { $0.element == 10 }.map { $0.offset + 1 }
    }

    /// The rows of one paragraph in content space. `containerTop` is
    /// where the text container begins.
    static func rows(
        of fragment: NSTextLayoutFragment, manager: NSTextLayoutManager, containerTop: CGFloat, lineStarts: [Int]
    ) -> [VisualRow] {
        let fragmentStart = manager.offset(
            from: manager.documentRange.location, to: fragment.rangeInElement.location)
        let textEnd = manager.offset(
            from: manager.documentRange.location, to: manager.documentRange.endLocation)
        let top = containerTop + fragment.layoutFragmentFrame.minY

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

#if os(iOS)
extension LineGeometry {
    struct Measurement {
        var layout: RowLayout
        /// Lines for which TextKit reported no row. They are not guessed, since a guessed position
        /// must never become an anchor of the schedule.
        var missingLines: [Int]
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
            rows += Self.rows(
                of: fragment, manager: manager, containerTop: textView.textContainerInset.top, lineStarts: lineStarts)
            return true
        }

        let layout = RowLayout(rows: rows)
        let found = Set(layout.rows.map(\.lineIndex))
        return Measurement(layout: layout, missingLines: lineStarts.indices.filter { !found.contains($0) })
    }
}
#endif
