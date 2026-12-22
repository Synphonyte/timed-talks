import Foundation
@testable import TimedTalks

extension Note {
    /// A long note with every kind of row in many sizes, ending with a blank line. The first line of
    /// each section has a timestamp, one minute apart.
    static let mixedRows = Note(lines: (1...20).flatMap { section in
        let long = "This paragraph is long enough to wrap into several rows on every device, "
            + "with **bold**, *italic* and `monospaced` words in between, so that rows of one line differ. "
        return [
            NoteLine(text: "# Section \(section)", timestamp: TalkTimestamp(minutes: section)),
            NoteLine(text: String(repeating: long, count: 1 + section % 4)),
            NoteLine(),
            NoteLine(text: "## Lists and symbols"),
            NoteLine(text: "- A short item"),
            NoteLine(text: "  1. An item with tall symbols: 👩‍🚀 🎤 ⏱️ and other scripts: 日本語, العربية, हिन्दी, ภาษาไทย"),
            NoteLine(text: "> " + long),
            NoteLine(text: "```"),
            NoteLine(text: "let elapsed = clock.now - start  // line \(section)"),
            NoteLine(text: "```"),
            NoteLine(text: "---"),
            NoteLine(text: "### A heading that is long enough to wrap on a phone in portrait orientation"),
            NoteLine(text: "Short line."),
        ]
    } + [NoteLine(text: "The end, followed by one blank line."), NoteLine()])
}
