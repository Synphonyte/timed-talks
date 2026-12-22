import Foundation
import Testing
#if os(macOS)
import AppKit
#else
import UIKit
#endif
@testable import TimedTalks

struct PresenterRendererTests {
    private func render(_ source: String, size: CGFloat = 20) -> NSAttributedString {
        PresenterRenderer(size: size).render(source.sourceLines.map { NoteLine(text: $0) })
    }

    private func font(_ text: NSAttributedString, at location: Int) -> PlatformFont? {
        text.attribute(.font, at: location, effectiveRange: nil) as? PlatformFont
    }

    private func paragraph(_ text: NSAttributedString, at location: Int = 0) -> NSParagraphStyle? {
        text.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
    }

    @Test(arguments: [
        ("# Title", "Title"), ("#", ""), ("a **b** *c* ~~d~~ `e`", "a b c d e"), ("***b***", "b"),
        ("- one", "•\tone"), ("  * *one*", "•\tone"), ("12. one", "12.\tone"), ("- ", "•\t"),
        ("> quote", "quote"), ("> - a", "•\ta"), ("---", "———"), ("> ---", "———"), ("> # a", "a"), ("\\*a\\*", "*a*"), ("2 * 3 * 4", "2 * 3 * 4"),
        ("👩‍🚀 *é*", "👩‍🚀 é"), ("", ""), ("  text", "text"),
    ])
    func markersAreHidden(source: String, expected: String) {
        #expect(render(source).string == expected)
    }

    @Test func codeIsKeptAsItIs() {
        #expect(render("```swift\n  # a *b*\n- c\n```\n*d*").string == "\n  # a *b*\n- c\n\nd")
    }

    @Test(arguments: ["", "\n", "# a\n\n- b\n---\n```\nc\n```\n> d\n", "```", "a\n```\n"])
    func everySourceLineStaysOneParagraph(source: String) {
        #expect(render(source).string.components(separatedBy: "\n").count == source.sourceLines.count)
    }

    @Test(arguments: ["> a", "> # a", "> - a", "- > a", "> ---"])
    func everythingInAQuoteIsMuted(source: String) {
        let text = render(source)
        for location in 0..<text.length {
            #expect(text.attribute(.foregroundColor, at: location, effectiveRange: nil) as? PlatformColor == .mutedText)
        }
        #expect(render("# a").attribute(.foregroundColor, at: 0, effectiveRange: nil) as? PlatformColor == .mainText)
    }

    @Test func fontsFollowTheTextSize() throws {
        let text = render("# Title\nplain `code`")
        #expect(try #require(font(text, at: 0)).pointSize == 32)
        #expect(try #require(font(text, at: 6)).pointSize == 20)
        #expect(try #require(font(text, at: 12)).pointSize == 18)
        #expect(try #require(font(render("plain", size: 40), at: 0)).pointSize == 40)
    }

    @Test func wrappedRowsOfAListItemAlign() throws {
        let item = try #require(paragraph(render("- one")))
        #expect(item.firstLineHeadIndent == 0)
        #expect(item.headIndent == 20)
        #expect(item.tabStops.map(\.location) == [20])
        // The text of an item and of a line indented below it begin at the same place.
        let nested = try #require(paragraph(render("  - two")))
        #expect(nested.firstLineHeadIndent == 20)
        #expect(nested.headIndent == 40)
        let quote = try #require(paragraph(render("> quote")))
        #expect(quote.firstLineHeadIndent == 20)
        #expect(quote.headIndent == 20)
    }

    @Test func largeTextLeavesRoomOnANarrowScreen() throws {
        let style = try #require(paragraph(render("> > " + String(repeating: " ", count: 40) + "123456. x", size: 72)))
        #expect(style.headIndent <= 260)
    }
}
