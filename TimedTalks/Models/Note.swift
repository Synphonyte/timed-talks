import Foundation

struct Note: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var createdAt: Date
    var modifiedAt: Date
    /// Never empty: a note without text has one blank line.
    private(set) var lines: [NoteLine]

    /// Line breaks inside of a line split it.
    init(id: UUID = UUID(), createdAt: Date = .now, modifiedAt: Date? = nil, lines: [NoteLine] = []) {
        self.id = id
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.lines = lines.isEmpty ? [NoteLine()] : lines.flatMap(\.splitAtLineBreaks)
    }

    var markdown: String { lines.map(\.text).joined(separator: "\n") }

    /// Without text and timestamps.
    var isBlank: Bool { lines.allSatisfy { $0.text.isEmpty && $0.timestamp == nil } }

    /// Replaces the whole text. Lines keep their ID and timestamp if they are unchanged at the
    /// beginning or the end of the note; the changed lines in between are paired in order.
    ///
    /// Good enough for the plain editor of M1; replaced by `LineIdentityReconciler` in M2.
    mutating func replaceText(with text: String) {
        let texts = text.sourceLines
        let common = min(lines.count, texts.count)
        var head = 0
        while head < common, lines[head].text == texts[head] { head += 1 }
        var tail = 0
        while tail < common - head, lines[lines.count - 1 - tail].text == texts[texts.count - 1 - tail] { tail += 1 }

        let old = lines[head..<(lines.count - tail)]
        var changed = texts[head..<(texts.count - tail)].map { NoteLine(text: $0) }
        for (index, line) in zip(changed.indices, old) {
            changed[index] = NoteLine(id: line.id, text: changed[index].text, timestamp: line.timestamp)
        }
        lines.replaceSubrange(old.indices, with: changed)
    }
}

struct NoteLine: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var text: String
    var timestamp: TalkTimestamp?

    init(id: UUID = UUID(), text: String = "", timestamp: TalkTimestamp? = nil) {
        self.id = id
        self.text = text
        self.timestamp = timestamp
    }

    /// The first part keeps ID and timestamp.
    fileprivate var splitAtLineBreaks: [NoteLine] {
        let parts = text.sourceLines
        return [NoteLine(id: id, text: parts[0], timestamp: timestamp)] + parts.dropFirst().map { NoteLine(text: $0) }
    }
}

// MARK: - Title and preview

extension Note {
    static let untitled = "New Note"

    /// The first line with text, without Markdown markers.
    var title: String {
        plainLines.first { _ in true }.map { String($0.prefix(80)) } ?? Self.untitled
    }

    /// The text that follows the title, without timestamps.
    var preview: String {
        var result = ""
        for line in plainLines.dropFirst() {
            result += result.isEmpty ? line : " " + line
            if result.count >= 120 { break }
        }
        return String(result.prefix(120))
    }

    /// The lines that have any text left without their Markdown markers.
    private var plainLines: some Sequence<String> {
        lines.lazy.map { MarkdownText.plainText(ofLine: $0.text) }.filter { !$0.isEmpty }
    }
}
