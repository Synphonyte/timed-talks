import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Turns Markdown source into the text that is shown while presenting.
///
/// Markers are hidden or replaced, but every source line stays exactly one paragraph, so that line
/// indices and timestamps apply to both.
struct PresenterRenderer {
    let size: CGFloat
    private let styler: MarkdownStyler

    init(size: CGFloat) {
        self.size = size
        styler = .presenter(size: size)
    }

    func render(_ lines: [NoteLine]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var fence = OpenFence.none
        for (index, line) in lines.enumerated() {
            let markdown = MarkdownLine(line.text, in: fence)
            fence = markdown.openFence
            let paragraph = render(markdown, source: Array(line.text.utf16))
            if index < lines.count - 1 {
                paragraph.append(NSAttributedString(string: "\n", attributes: styler.attributes(markdown.block, [])))
            }
            paragraph.addAttribute(
                .paragraphStyle, value: paragraphStyle(of: markdown, source: Array(line.text.utf16)),
                range: NSRange(location: 0, length: paragraph.length))
            // Also for headings and list items in a quote.
            if markdown.prefixes.contains(.quote) {
                paragraph.addAttribute(
                    .foregroundColor, value: PlatformColor.mutedText,
                    range: NSRange(location: 0, length: paragraph.length))
            }
            result.append(paragraph)
        }
        return result
    }

    private func render(_ line: MarkdownLine, source: [UInt16]) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        func append(_ text: String, _ style: MarkdownLine.InlineStyle = []) {
            result.append(NSAttributedString(string: text, attributes: styler.attributes(line.block, style)))
        }

        switch line.prefixes.last {
        case .bullet: append("•\t")
        case .number(let range): append(String(decoding: source[range], as: UTF16.self) + "\t")
        case .quote, nil: break
        }
        if line.block == .rule {
            append("———", .marker)
            return result
        }
        for run in line.runs where !run.style.contains(.marker) {
            let range = max(run.range.lowerBound, line.textStart)..<max(run.range.upperBound, line.textStart)
            if !range.isEmpty { append(String(decoding: source[range], as: UTF16.self), run.style) }
        }
        return result
    }

    // MARK: - Indentation

    /// The width of one character of indentation in the source.
    private var column: CGFloat { size / 2 }

    /// Leaves room for the text on a narrow screen, also with the largest text.
    private static let maximumIndent: CGFloat = 160
    private static let maximumMarkerWidth: CGFloat = 100

    private func paragraphStyle(of line: MarkdownLine, source: [UInt16]) -> NSParagraphStyle {
        // The marker of a list item stands in front of the text, all others are only indentation.
        let markerLength = switch line.prefixes.last {
        case .bullet: 1
        case .number(let range): range.count
        case .quote, nil: 0
        }
        let markerWidth = markerLength == 0 ? 0 : min(CGFloat(markerLength + 1) * column, Self.maximumMarkerWidth)

        let style = NSMutableParagraphStyle()
        style.lineSpacing = size * 0.2
        style.firstLineHeadIndent = min(CGFloat(outerColumns(of: line, source: source)) * column, Self.maximumIndent)
        style.headIndent = style.firstLineHeadIndent + markerWidth
        style.tabStops = markerLength == 0 ? [] : [NSTextTab(textAlignment: .natural, location: style.headIndent)]
        style.defaultTabInterval = column * 4
        return style
    }

    /// The indentation in front of the text, or of the marker of a list item.
    private func outerColumns(of line: MarkdownLine, source: [UInt16]) -> Int {
        guard line.block != .code, line.block != .codeFence else { return 0 }
        let spaces = source.prefix { $0 == 0x20 || $0 == 0x09 }.reduce(0) { $0 + ($1 == 0x09 ? 4 : 1) }
        return line.prefixes.dropLast().reduce(spaces) { columns, prefix in
            switch prefix {
            case .quote, .bullet: columns + 2
            case .number(let range): columns + range.count + 1
            }
        } + (line.prefixes.last == .quote ? 2 : 0)
    }
}

extension MarkdownStyler {
    /// For the text that is left once the markers are hidden.
    fileprivate static func presenter(size: CGFloat) -> MarkdownStyler {
        MarkdownStyler { block, inline in
            [
                .font: font(block, inline, size: size),
                .foregroundColor: inline.contains(.marker) ? PlatformColor.mutedText : PlatformColor.mainText,
                .strikethroughStyle: inline.contains(.strikethrough) ? NSUnderlineStyle.single.rawValue : 0,
            ]
        }
    }
}
