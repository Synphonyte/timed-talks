import Foundation
@testable import TimedTalks

extension RowLayout {
    /// Lines with the given number of rows, each 20 pt high and 10 characters long, so that the
    /// center of row `n` is at `20 * n + 10`.
    static func uniform(rowsPerLine: [Int], rowHeight: CGFloat = 20, charactersPerRow: Int = 10) -> RowLayout {
        var rows: [VisualRow] = []
        for (line, count) in rowsPerLine.enumerated() {
            for _ in 0..<count {
                let index = rows.count
                rows.append(VisualRow(
                    lineIndex: line,
                    characters: index * charactersPerRow..<(index + 1) * charactersPerRow,
                    minY: CGFloat(index) * rowHeight, maxY: CGFloat(index + 1) * rowHeight))
            }
        }
        return RowLayout(rows: rows)
    }

    /// `count` lines of one row each.
    static func lines(_ count: Int, rowHeight: CGFloat = 20) -> RowLayout {
        uniform(rowsPerLine: Array(repeating: 1, count: count), rowHeight: rowHeight)
    }
}

/// Timestamps for `count` lines, given as line index and minutes.
func timestamps(_ values: [Int: Int], count: Int) -> [Int?] {
    (0..<count).map { values[$0] }
}
