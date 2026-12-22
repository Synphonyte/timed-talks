#if os(iOS)
import Testing
import UIKit
@testable import TimedTalks

/// The schedule relies on positions that are read before the rows are on the screen, and TextKit 2
/// only estimates some of them unless it is made to lay out everything.
@MainActor
struct LineGeometryTests {
    private nonisolated static let sizes = [
        CGSize(width: 390, height: 700), CGSize(width: 750, height: 330), CGSize(width: 1024, height: 1300),
    ]

    private func makeTextView(size: CGSize, textSize: CGFloat) -> UITextView {
        let textView = UITextView(usingTextLayoutManager: true)
        textView.frame = CGRect(origin: .zero, size: size)
        textView.textContainerInset = UIEdgeInsets(top: 50, left: 20, bottom: 0, right: 20)
        textView.attributedText = PresenterRenderer(size: textSize).render(Note.mixedRows.lines)
        textView.layoutIfNeeded()
        return textView
    }

    private func measure(_ textView: UITextView) throws -> LineGeometry.Measurement {
        try #require(LineGeometry.measure(textView, lineStarts: LineGeometry.lineStarts(of: textView.text)))
    }

    @Test func everyLineOfALongNoteHasRowsInOrder() throws {
        let measurement = try measure(makeTextView(size: Self.sizes[0], textSize: 28))
        let rows = measurement.layout.rows
        #expect(measurement.missingLines.isEmpty)
        #expect(Set(rows.map(\.lineIndex)).count == Note.mixedRows.lines.count)
        #expect(rows.count > Note.mixedRows.lines.count)
        for (above, below) in zip(rows, rows.dropFirst()) {
            #expect(above.maxY <= below.minY + 0.5)
            #expect(above.characters.upperBound == below.characters.lowerBound)
        }
    }

    /// UIKit places the caret independently of `LineGeometry`, including the inset.
    @Test func rowsAreWhereTheTextViewShowsThem() throws {
        let textView = makeTextView(size: Self.sizes[0], textSize: 28)
        for row in try measure(textView).layout.rows {
            let position = try #require(
                textView.position(from: textView.beginningOfDocument, offset: row.characters.lowerBound))
            let caret = textView.caretRect(for: position)
            #expect(caret.midY > row.minY && caret.midY < row.maxY, "Line \(row.lineIndex + 1)")
        }
    }

    /// Scrolls through the whole note and compares every row with where it was expected.
    @Test(arguments: sizes, [CGFloat(20), 28, 48])
    func rowsStayWhereTheyWereMeasured(size: CGSize, textSize: CGFloat) throws {
        let textView = makeTextView(size: size, textSize: textSize)
        let layout = try measure(textView).layout
        textView.contentInset.bottom = size.height * 2 / 3
        textView.layoutIfNeeded()
        let manager = try #require(textView.textLayoutManager)
        // The text view takes over the measured height only when it lays out its viewport.
        manager.textViewportLayoutController.layoutViewport()
        let contentHeight = textView.contentSize.height
        #expect(abs(contentHeight - layout.contentHeight) <= 1)

        let lineStarts = LineGeometry.lineStarts(of: textView.text)
        var seen: Set<Int> = []
        var offset: CGFloat = 0
        while offset < layout.contentHeight {
            textView.contentOffset.y = offset
            textView.layoutIfNeeded()
            manager.textViewportLayoutController.layoutViewport()
            #expect(textView.contentOffset.y == offset)
            #expect(textView.contentSize.height == contentHeight)
            let viewport = try #require(manager.textViewportLayoutController.viewportRange)
            manager.enumerateTextLayoutFragments(from: viewport.location) { fragment in
                let rows = LineGeometry.rows(
                    of: fragment, manager: manager, containerTop: textView.textContainerInset.top,
                    lineStarts: lineStarts)
                for row in rows where row.height > 0 {
                    let expected = layout.row(startingAt: row.characters.lowerBound)
                    #expect(expected?.characters == row.characters)
                    #expect(abs((expected?.minY ?? .infinity) - row.minY) <= 1)
                    #expect(abs((expected?.maxY ?? .infinity) - row.maxY) <= 1)
                    seen.insert(row.characters.lowerBound)
                }
                return fragment.rangeInElement.endLocation.compare(viewport.endLocation) == .orderedAscending
            }
            offset += (size.height / 2).rounded()
        }
        #expect(seen.count == layout.rows.count)
    }
}
#endif
