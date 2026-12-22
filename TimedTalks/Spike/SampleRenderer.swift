#if os(iOS)
import UIKit

/// M0 only: just enough Markdown for mixed fonts. Replaced by a renderer based on `MarkdownLine` in M4.
///
/// Hides markup but keeps one paragraph per source line.
enum SampleRenderer {
    static func render(_ note: SampleNote, size: CGFloat) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var isInCodeBlock = false
        for (index, line) in note.lines.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: "\n", attributes: attributes(size: size))) }
            if line.text.hasPrefix("```") {
                // The fence itself stays as an empty line.
                isInCodeBlock.toggle()
            } else if isInCodeBlock {
                result.append(NSAttributedString(
                    string: line.text,
                    attributes: attributes(
                        size: size, font: .monospacedSystemFont(ofSize: size * 0.85, weight: .regular))))
            } else {
                result.append(render(line: line.text, size: size))
            }
        }
        return result
    }

    private static func render(line: String, size: CGFloat) -> NSAttributedString {
        var text = line, size = size, isHeading = false
        let level = line.prefix { $0 == "#" }.count
        if (1...3).contains(level), line.dropFirst(level).first == " " {
            text = String(line.dropFirst(level + 1))
            size *= [1.6, 1.35, 1.15][level - 1]
            isHeading = true
        } else if line.hasPrefix("- ") {
            text = "• " + line.dropFirst(2)
        }

        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let parsed = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        let result = NSMutableAttributedString()
        for run in parsed.runs {
            let intent = run.inlinePresentationIntent ?? []
            var font = UIFont.systemFont(
                ofSize: size, weight: isHeading || intent.contains(.stronglyEmphasized) ? .bold : .regular)
            if intent.contains(.code) {
                font = .monospacedSystemFont(ofSize: size * 0.9, weight: .regular)
            } else if intent.contains(.emphasized) {
                font = .italicSystemFont(ofSize: size)
            }
            result.append(NSAttributedString(
                string: String(parsed[run.range].characters), attributes: attributes(size: size, font: font)))
        }
        return result
    }

    private static func attributes(size: CGFloat, font: UIFont? = nil) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = size * 0.2
        return [
            .font: font ?? .systemFont(ofSize: size),
            .foregroundColor: UIColor.label,
            .paragraphStyle: paragraph,
        ]
    }
}
#endif
