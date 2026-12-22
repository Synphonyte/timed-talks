import Foundation

extension String {
    /// The text split into source lines. There is always at least one.
    ///
    /// Only `\n` ends a line in the app. All other line and paragraph breaks are converted here.
    var sourceLines: [String] {
        var lines: [String] = []
        var line = String.UnicodeScalarView()
        var previous: Unicode.Scalar?
        for scalar in unicodeScalars {
            switch scalar {
            case "\n" where previous == "\r":
                break
            case "\n", "\r", "\u{85}", "\u{2028}", "\u{2029}":
                lines.append(String(line))
                line = String.UnicodeScalarView()
            default:
                line.append(scalar)
            }
            previous = scalar
        }
        return lines + [String(line)]
    }

    /// Whether both consist of the same code units, unlike `==`.
    func hasSameCharacters(as other: String) -> Bool {
        utf8.elementsEqual(other.utf8)
    }
}

/// Removes Markdown markers for the title and preview in the note list.
enum MarkdownText {
    /// Empty for lines that consist of markers only, such as rules and code fences.
    static func plainText(ofLine line: String) -> String {
        // Titles and previews are short; this keeps very long lines cheap.
        let text = String(line.prefix(500))
        let markdown = MarkdownLine(text)
        if markdown.block == .rule || markdown.block == .codeFence { return "" }
        let characters = Array(text.utf16)
        let plain = markdown.runs.filter { !$0.style.contains(.marker) }.flatMap { characters[$0.range] }
        return String(decoding: plain, as: UTF16.self)
            .replacing(/!?\[([^\]]*)\]\([^)]*\)/) { $0.output.1 }
            .trimmingCharacters(in: .whitespaces)
    }
}
