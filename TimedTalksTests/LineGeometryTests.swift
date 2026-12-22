#if os(iOS)
import Testing
import UIKit
@testable import TimedTalks

@MainActor
struct LineGeometryTests {
    @Test func everyLineOfTheLongNoteHasRowsInOrder() throws {
        let textView = UITextView(usingTextLayoutManager: true)
        textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        let text = SampleRenderer.render(.positionTest, size: 28)
        textView.attributedText = text
        textView.layoutIfNeeded()

        let measurement = try #require(
            LineGeometry.measure(textView, lineStarts: LineGeometry.lineStarts(of: text.string)))
        let rows = measurement.layout.rows
        #expect(measurement.missingLines.isEmpty)
        #expect(Set(rows.map(\.lineIndex)).count == SampleNote.positionTest.lines.count)
        #expect(rows.count > SampleNote.positionTest.lines.count)
        for (above, below) in zip(rows, rows.dropFirst()) {
            #expect(above.maxY <= below.minY + 0.5)
            #expect(above.characters.upperBound == below.characters.lowerBound)
        }
    }

    /// UIKit places the caret independently of `LineGeometry`, including the inset.
    @Test func rowsAreWhereTheTextViewShowsThem() throws {
        let textView = UITextView(usingTextLayoutManager: true)
        textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        textView.textContainerInset = UIEdgeInsets(top: 50, left: 20, bottom: 0, right: 20)
        let text = SampleRenderer.render(.talk, size: 28)
        textView.attributedText = text
        textView.layoutIfNeeded()

        let measurement = try #require(
            LineGeometry.measure(textView, lineStarts: LineGeometry.lineStarts(of: text.string)))
        for row in measurement.layout.rows {
            let position = try #require(
                textView.position(from: textView.beginningOfDocument, offset: row.characters.lowerBound))
            let caret = textView.caretRect(for: position)
            #expect(caret.midY > row.minY && caret.midY < row.maxY, "Line \(row.lineIndex + 1)")
        }
    }

    @Test func renderingKeepsOneParagraphPerSourceLine() {
        for note in SampleNote.all {
            let text = SampleRenderer.render(note, size: 20).string
            #expect(LineGeometry.lineStarts(of: text).count == note.lines.count)
        }
    }
}
#endif
