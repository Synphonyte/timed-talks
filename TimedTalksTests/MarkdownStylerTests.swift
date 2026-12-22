import Foundation
import Testing
@testable import TimedTalks

struct MarkdownLineTests {
    /// Describes the styles by one letter per character: s(trong), e(mphasis), b(oth), x for
    /// strikethrough, c(ode), "." for markers and "-" for plain text.
    private func styles(_ text: String) -> String {
        let line = MarkdownLine(text)
        #expect(line.runs.map(\.range.count).reduce(0, +) == text.utf16.count)
        return line.runs.map { run in
            let letter = switch run.style {
            case []: "-"
            case .strong: "s"
            case .emphasis: "e"
            case [.strong, .emphasis]: "b"
            case .strikethrough: "x"
            case .code: "c"
            case let style where style.contains(.marker): "."
            default: "?"
            }
            return String(repeating: letter, count: run.range.count)
        }.joined()
    }

    @Test(arguments: [
        ("text", .text), ("", .text), ("# One", .heading(1)), ("###### Six", .heading(6)), ("#", .heading(1)),
        ("####### Seven", .text), ("#hashtag", .text), ("> quote", .quote), (">quote", .quote), ("> # Title", .heading(1)),
        ("---", .rule), ("* * *", .rule), ("> ---", .rule), ("__", .text), ("--", .text), ("- - -x", .text), ("- [ ] task", .text),
        ("```", .codeFence), ("```swift", .codeFence), ("~~~ a`b", .codeFence), ("```a`b", .text), ("``", .text),
        ("    ```", .text),
    ] as [(String, MarkdownLine.Block)])
    func blocks(text: String, block: MarkdownLine.Block) {
        #expect(MarkdownLine(text).block == block)
    }

    @Test(arguments: [
        ("a *b* c", "--.e.--"),
        ("a **b** c", "--..s..--"),
        ("***b***", "...b..."),
        ("**a *b* c**", "..ss.b.ss.."),
        ("_a_ and __b__", ".e.-----..s.."),
        ("snake_case_name", "---------------"),
        ("2 * 3 * 4", "---------"),
        ("**open", "------"),
        ("*a **b*", "----.e."),
        ("~~a~~ ~b~", "..x..----"),
        ("`a*b*` *c*", ".cccc.-.e."),
        ("``a`b``", "..ccc.."),
        ("`open *a*", "------.e."),
        ("\\*a\\*", ".--.-"),
        ("# *a*", ".-.e."),
        ("- one", ".----"),
        ("12. one", "...----"),
        ("1.5 hours", "---------"),
        ("  * one", "--.----"),
        ("> - **a**", ".-.-..s.."),
        ("👩‍🚀 *é*", "------.e."),
        ("**„Zitat“** x", "..sssssss..--"),
        ("*a**b*", ".eeee."),
    ])
    func inlineStyles(text: String, expected: String) {
        #expect(styles(text) == expected)
    }

    @Test(arguments: [
        ("text", [], 0), ("  text", [], 2), ("## Title", [], 3), ("#", [], 1), ("- one", [.bullet], 2),
        ("* *one*", [.bullet], 2), ("12. one", [.number(0..<3)], 4), ("  3) one", [.number(2..<4)], 5),
        ("> - # a", [.quote, .bullet], 6), (">> a", [.quote, .quote], 3), ("**a**", [], 0), ("\\- a", [], 0),
    ] as [(String, [MarkdownLine.Prefix], Int)])
    func prefixes(text: String, prefixes: [MarkdownLine.Prefix], textStart: Int) {
        #expect(MarkdownLine(text).prefixes == prefixes)
        #expect(MarkdownLine(text).textStart == textStart)
    }

    @Test func codeBlocksEndWithTheirOwnFence() {
        var fence = OpenFence.none
        let blocks = ["````", "```", "~~~~", "# a *b*", "`````  ", "text"].map { text in
            let line = MarkdownLine(text, in: fence)
            fence = line.openFence
            return line.block
        }
        #expect(blocks == [.codeFence, .code, .code, .code, .codeFence, .text])
    }

    @Test func longLinesOfDelimitersAreFast() {
        let clock = ContinuousClock()
        for text in [String(repeating: "*a _b ", count: 2000), String(repeating: "`a ", count: 500), String(repeating: "**", count: 5000)] {
            #expect(clock.measure { _ = MarkdownLine(text) } < .seconds(5))
        }
    }
}

struct MarkdownStylerTests {
    private static let block = NSAttributedString.Key("block")
    private static let inline = NSAttributedString.Key("inline")

    private let styler = MarkdownStyler { block, inline in
        [Self.block: "\(block)", Self.inline: inline.rawValue]
    }

    private func styled(_ text: String) -> NSMutableAttributedString {
        let result = NSMutableAttributedString(string: text)
        styler.style(result)
        return result
    }

    private func blocks(_ text: NSAttributedString) -> [String] {
        var location = 0
        return text.string.components(separatedBy: "\n").map { line in
            defer { location += line.utf16.count + 1 }
            return location < text.length ? text.attribute(Self.block, at: location, effectiveRange: nil) as? String ?? "none" : ""
        }
    }

    @Test func stylingKeepsTheCharacters() {
        let source = "# Title\n\n- **one** `two`\n```\n# code\n```\n> quote\r\u{2028}x\n"
        let text = styled(source)
        #expect(text.string == source)
        text.enumerateAttribute(Self.block, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            #expect(value != nil)
        }
        #expect(blocks(text) == ["heading(1)", "text", "text", "codeFence", "code", "codeFence", "quote", ""])
    }

    @Test func typingAFenceRestylesTheLinesBelow() {
        let text = styled("a\nb\nc")
        edit(text, 2..<2, "```\n")
        #expect(blocks(text) == ["text", "codeFence", "code", "code"])
        edit(text, 8..<8, "```\n")
        #expect(blocks(text) == ["text", "codeFence", "code", "codeFence", "text"])
        // Without the first fence, the second one opens a block.
        edit(text, 2..<3, "")
        #expect(blocks(text) == ["text", "text", "text", "codeFence", "code"])
    }

    @Test func typingInALineRestylesOnlyThatLine() {
        let text = styled("# a\nb\nc")
        for location in [0, 6] { text.addAttribute(Self.block, value: "untouched", range: NSRange(location: location, length: 1)) }
        edit(text, 5..<5, "x")
        #expect(blocks(text) == ["untouched", "text", "untouched"])
    }

    @Test func aLineBreakRestylesBothLines() {
        let text = styled("# Title")
        edit(text, 3..<3, "\n")
        #expect(blocks(text) == ["heading(1)", "text"])
        edit(text, 3..<4, "")
        #expect(blocks(text) == ["heading(1)"])
    }

    @Test func typedTextLooksLikeItsLine() {
        let text = styled("# Title\n\n```\n\n")
        func block(at location: Int) -> String? { styler.typingAttributes(at: location, in: text)[Self.block] as? String }
        #expect(block(at: 3) == "heading(1)")
        #expect(block(at: 8) == "text")
        #expect(block(at: 13) == "code")
        #expect(block(at: 14) == "code")
        #expect(styler.typingAttributes(at: 0, in: NSAttributedString(string: ""))[Self.block] as? String == "text")
    }

    /// Restyling after each edit leads to the same as styling the whole text.
    @Test(arguments: 0..<30)
    func restylingIsComplete(seed: Int) {
        var random = SeededGenerator(seed: UInt64(seed))
        let pieces = ["```", "`", "\n", "\n", "~~~\n", "# ", "> ", "a", "*b*", "- ", "text\n"]
        let text = styled("a\n```\nb\n```\nc")
        for _ in 0..<200 {
            let start = Int.random(in: 0...text.length, using: &random)
            let end = min(text.length, start + Int.random(in: 0...4, using: &random))
            edit(text, start..<end, Bool.random(using: &random) ? pieces.randomElement(using: &random)! : "")
            #expect(text == styled(text.string))
        }
    }

    /// Inserted text takes over the attributes around it, as in a text view.
    private func edit(_ text: NSMutableAttributedString, _ range: Range<Int>, _ replacement: String) {
        text.replaceCharacters(in: NSRange(range), with: replacement)
        styler.style(text, edited: range.lowerBound..<(range.lowerBound + replacement.utf16.count))
    }
}
