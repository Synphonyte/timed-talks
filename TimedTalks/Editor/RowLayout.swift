import Foundation

/// One visual row: a wrapped line of text as it appears on the screen.
struct VisualRow: Equatable, Sendable {
    /// Index of the source line the row belongs to.
    var lineIndex: Int
    /// UTF-16 range in the whole text.
    var characters: Range<Int>
    var minY: CGFloat
    var maxY: CGFloat

    var height: CGFloat { maxY - minY }
    var center: CGFloat { (minY + maxY) / 2 }
}

/// The positions of all visual rows of a note, in content space and from top to bottom.
struct RowLayout: Equatable, Sendable {
    /// Rows without height are left out; they can neither be read nor be current.
    let rows: [VisualRow]
    /// Height of the text, without the empty space added below it.
    let contentHeight: CGFloat

    init(rows: [VisualRow]) {
        self.rows = rows.filter { $0.height > 0 }
        contentHeight = self.rows.last?.maxY ?? 0
    }

    /// The row whose center is closest to `position`; exactly between two rows it is the upper one.
    func row(closestTo position: CGFloat) -> VisualRow? {
        let next = firstIndex { $0.center >= position }
        guard next < rows.count else { return rows.last }
        guard next > 0 else { return rows.first }
        let above = rows[next - 1], below = rows[next]
        return position - above.center <= below.center - position ? above : below
    }

    func firstRow(ofLine lineIndex: Int) -> VisualRow? {
        let index = firstIndex { $0.lineIndex >= lineIndex }
        guard index < rows.count, rows[index].lineIndex == lineIndex else { return nil }
        return rows[index]
    }

    /// The row whose text begins at `character`.
    func row(startingAt character: Int) -> VisualRow? {
        let index = firstIndex { $0.characters.lowerBound >= character }
        guard index < rows.count, rows[index].characters.lowerBound == character else { return nil }
        return rows[index]
    }

    /// Finds the place that shows the same text after the note was laid out again: the same
    /// character, or the same distance above or below the text.
    func convert(_ position: CGFloat, to other: RowLayout) -> CGFloat {
        guard let first = rows.first, let last = rows.last,
              let otherFirst = other.rows.first, let otherLast = other.rows.last
        else { return position }
        if position < first.minY { return otherFirst.minY + (position - first.minY) }
        if position > last.maxY { return otherLast.maxY + (position - last.maxY) }

        let row = rows[max(0, firstIndex { $0.minY > position } - 1)]
        // The middle of the row, so that repeated conversions do not drift in one direction.
        let character = (row.characters.lowerBound + row.characters.upperBound) / 2
        let otherRow = other.rows[max(0, other.firstIndex { $0.characters.lowerBound > character } - 1)]
        // The gap below a row counts as its lower edge.
        let fraction = min(1, (position - row.minY) / row.height)
        return otherRow.minY + fraction * otherRow.height
    }

    /// Binary search; `predicate` must be false for the first rows and true for all that follow.
    private func firstIndex(where predicate: (VisualRow) -> Bool) -> Int {
        var low = 0, high = rows.count
        while low < high {
            let middle = (low + high) / 2
            if predicate(rows[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}

/// A position remembered together with the layout it was taken in. Converting from the original
/// each time keeps it exact during live resizing, where the text is laid out again many times.
struct PlaceInText: Equatable, Sendable {
    var layout: RowLayout
    var position: CGFloat

    func position(in other: RowLayout) -> CGFloat {
        other == layout ? position : layout.convert(position, to: other)
    }
}
