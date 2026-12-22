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
        var text = String(line.prefix(500)).trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("```") || text.hasPrefix("~~~") || text.wholeMatch(of: /([-*_])(\s*\1){2,}/) != nil {
            return ""
        }
        while let marker = text.prefixMatch(of: /(#{1,6}|>|[-*+]|\d{1,9}[.)])(\s+|$)|>/) {
            text.removeSubrange(marker.range)
        }
        return text
            .replacing(/!?\[([^\]]*)\]\([^)]*\)/) { $0.output.1 }
            .replacing(/`([^`]+)`/) { $0.output.1 }
            .replacing(/(\*\*|~~)(\S|\S.*?\S)\1/) { $0.output.2 }
            .replacing(/\*(\S|\S.*?\S)\*/) { $0.output.1 }
            // Underscores inside of words, as in snake_case, are not emphasis.
            .replacing(/(^|\W)(__?)([^\s_]|[^\s_].*?[^\s_])\2(?=\W|$)/) { $0.output.1 + $0.output.3 }
            .trimmingCharacters(in: .whitespaces)
    }
}
