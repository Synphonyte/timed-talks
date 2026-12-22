import Foundation

/// The Markdown structure of one source line. The app supports a subset that needs no more context
/// than whether the line is inside of a fenced code block.
struct MarkdownLine: Equatable, Sendable {
    enum Block: Hashable, Sendable {
        case text
        /// From 1 to 6.
        case heading(Int)
        case quote
        case rule
        /// The first or last line of a code block.
        case codeFence
        case code
    }

    struct InlineStyle: OptionSet, Hashable, Sendable {
        let rawValue: Int

        static let strong = InlineStyle(rawValue: 1)
        static let emphasis = InlineStyle(rawValue: 2)
        static let strikethrough = InlineStyle(rawValue: 4)
        static let code = InlineStyle(rawValue: 8)
        /// Markdown syntax, not part of the text itself.
        static let marker = InlineStyle(rawValue: 16)
    }

    /// What a line begins with, apart from the marker of a heading.
    enum Prefix: Equatable, Sendable {
        case quote
        case bullet
        /// The number of a list item with its punctuation, in UTF-16 offsets in the line.
        case number(Range<Int>)
    }

    struct Run: Equatable, Sendable {
        /// UTF-16 offsets in the line.
        var range: Range<Int>
        var style: InlineStyle
    }

    var block: Block
    /// Covers the whole line without gaps.
    var runs: [Run]
    /// The code block that is open after this line.
    var openFence: OpenFence
    /// From the outside in.
    var prefixes: [Prefix]
    /// Where the text begins, behind all markers and spaces at the start of the line. Code is kept
    /// as it is, so there this is 0.
    var textStart: Int
}

/// The code block a line is in, if any. A block is only closed by the characters that opened it.
///
/// The value is the number of characters of the opening fence, negative for tildes, 0 outside.
struct OpenFence: RawRepresentable, Hashable, Sendable {
    var rawValue: Int

    static let none = OpenFence(rawValue: 0)
}

extension MarkdownLine {
    /// `text` is one line without its line break.
    init(_ text: String, in fence: OpenFence = .none) {
        var parser = LineParser(characters: Array(text.utf16))
        (block, openFence) = parser.parse(in: fence)
        runs = parser.runs
        prefixes = parser.prefixes
        textStart = parser.textStart
    }
}

private struct LineParser {
    typealias Style = MarkdownLine.InlineStyle

    let characters: [UInt16]
    var styles: [Style]
    private(set) var prefixes: [MarkdownLine.Prefix] = []
    private(set) var textStart = 0

    init(characters: [UInt16]) {
        self.characters = characters
        styles = Array(repeating: [], count: characters.count)
    }

    var runs: [MarkdownLine.Run] {
        var runs: [MarkdownLine.Run] = []
        for (index, style) in styles.enumerated() {
            if runs.last?.style == style {
                runs[runs.count - 1].range = runs.last!.range.lowerBound..<(index + 1)
            } else {
                runs.append(MarkdownLine.Run(range: index..<(index + 1), style: style))
            }
        }
        return runs
    }

    private mutating func add(_ style: Style, to range: Range<Int>) {
        for index in range { styles[index].insert(style) }
    }

    // MARK: - Blocks

    mutating func parse(in fence: OpenFence) -> (MarkdownLine.Block, OpenFence) {
        let all = characters.indices
        if fence != .none {
            guard let end = self.fence(isOpening: false),
                  fence.rawValue.signum() == end.rawValue.signum(), abs(end.rawValue) >= abs(fence.rawValue)
            else { return (.code, fence) }
            add(.marker, to: all)
            return (.codeFence, .none)
        }
        if let start = self.fence(isOpening: true) {
            add(.marker, to: all)
            return (.codeFence, start)
        }

        var block = MarkdownLine.Block.text
        var position = 0
        while true {
            let start = skipSpaces(from: position)
            textStart = start
            if isRule(from: start) {
                add(.marker, to: start..<characters.count)
                return (block == .quote ? .quote : .rule, .none)
            }
            if let end = quoteMarker(at: start) {
                block = .quote
                prefixes.append(.quote)
                add(.marker, to: start..<end)
                position = end
            } else if let end = listMarker(at: start) {
                prefixes.append(characters[start].isDigit ? .number(start..<end) : .bullet)
                add(.marker, to: start..<end)
                position = end
            } else if let level = headingLevel(at: start) {
                add(.marker, to: start..<(start + level))
                textStart = skipSpaces(from: start + level)
                parseInline(from: start + level)
                return (.heading(level), .none)
            } else {
                parseInline(from: start)
                return (block, .none)
            }
        }
    }

    private func character(at index: Int) -> UInt16? { characters.indices.contains(index) ? characters[index] : nil }

    private func runLength(at start: Int) -> Int {
        guard let first = character(at: start) else { return 0 }
        return characters[start...].prefix { $0 == first }.count
    }

    private func skipSpaces(from start: Int) -> Int {
        start + characters[start...].prefix { $0 == .space || $0 == .tab }.count
    }

    /// Whether a marker ending before `index` is separated from the text that follows.
    private func isSeparated(at index: Int) -> Bool {
        guard let next = character(at: index) else { return true }
        return next == .space || next == .tab
    }

    private func fence(isOpening: Bool) -> OpenFence? {
        let start = skipSpaces(from: 0)
        guard start <= 3, let first = character(at: start), first == .backtick || first == .tilde else { return nil }
        let length = runLength(at: start)
        let rest = characters[(start + length)...]
        guard length >= 3, isOpening ? first == .tilde || !rest.contains(.backtick) : rest.allSatisfy(\.isSpace)
        else { return nil }
        return OpenFence(rawValue: first == .tilde ? -length : length)
    }

    private func isRule(from start: Int) -> Bool {
        guard let first = character(at: start), [.dash, .asterisk, .underscore].contains(first) else { return false }
        let rest = characters[start...]
        return rest.allSatisfy { $0 == first || $0.isSpace } && rest.count { $0 == first } >= 3
    }

    private func quoteMarker(at start: Int) -> Int? {
        character(at: start) == .greaterThan ? start + 1 : nil
    }

    private func listMarker(at start: Int) -> Int? {
        guard let first = character(at: start) else { return nil }
        if [.dash, .asterisk, .plus].contains(first) { return isSeparated(at: start + 1) ? start + 1 : nil }
        let digits = characters[start...].prefix(while: \.isDigit).count
        guard 1...9 ~= digits, let end = character(at: start + digits), end == .period || end == .closingParenthesis,
              isSeparated(at: start + digits + 1) else { return nil }
        return start + digits + 1
    }

    private func headingLevel(at start: Int) -> Int? {
        guard character(at: start) == .hash else { return nil }
        let level = runLength(at: start)
        return level <= 6 && isSeparated(at: start + level) ? level : nil
    }

    // MARK: - Inline

    /// A run of `*`, `_` or `~` that may begin or end a styled range.
    private struct Delimiter {
        var character: UInt16
        /// The characters that are not used yet.
        var range: Range<Int>
        /// The length of the whole run in the text.
        var length: Int
        var canOpen: Bool
        var canClose: Bool
    }

    private mutating func parseInline(from start: Int) {
        var delimiters: [Delimiter] = []
        var position = start
        while position < characters.count {
            let current = characters[position]
            switch current {
            case .backslash where character(at: position + 1)?.isASCIIPunctuation == true:
                add(.marker, to: position..<(position + 1))
                position += 2
            case .backtick:
                let length = runLength(at: position)
                if let end = closingBackticks(length: length, from: position + length) {
                    add(.code, to: position..<(end + length))
                    add(.marker, to: position..<(position + length))
                    add(.marker, to: end..<(end + length))
                    position = end + length
                } else {
                    position += length
                }
            case .asterisk, .underscore, .tilde:
                let length = runLength(at: position)
                if current != .tilde || length == 2 {
                    delimiters.append(delimiter(at: position, length: length))
                }
                position += length
            default:
                position += 1
            }
        }
        pair(&delimiters)
    }

    private func closingBackticks(length: Int, from start: Int) -> Int? {
        var position = start
        while position < characters.count {
            if characters[position] == .backtick {
                let found = runLength(at: position)
                if found == length { return position }
                position += found
            } else {
                position += 1
            }
        }
        return nil
    }

    /// The rules of CommonMark: a run opens if text follows directly, and closes if text comes
    /// directly before. Underscores inside of a word do neither.
    private func delimiter(at start: Int, length: Int) -> Delimiter {
        let kind = characters[start]
        let before = start > 0 ? CharacterKind(before: start, in: characters) : .space
        let after = start + length < characters.count ? CharacterKind(at: start + length, in: characters) : .space
        let opens = after != .space && (after != .punctuation || before != .other)
        let closes = before != .space && (before != .punctuation || after != .other)
        return Delimiter(
            character: kind, range: start..<(start + length), length: length,
            canOpen: opens && (kind != .underscore || !closes || before == .punctuation),
            canClose: closes && (kind != .underscore || !opens || after == .punctuation))
    }

    /// Pairs each closing run with the closest matching run before it.
    private mutating func pair(_ delimiters: inout [Delimiter]) {
        var closer = 0
        while closer < delimiters.count {
            guard delimiters[closer].canClose,
                  let opener = delimiters[..<closer].lastIndex(where: { matches($0, delimiters[closer]) })
            else { closer += 1; continue }

            let left = delimiters[opener].range, right = delimiters[closer].range
            let length = min(left.count, right.count, 2)
            let style: Style = delimiters[closer].character == .tilde
                ? .strikethrough : length == 2 ? .strong : .emphasis
            let start = left.upperBound - length, end = right.lowerBound + length
            add(style, to: start..<end)
            add(.marker, to: start..<left.upperBound)
            add(.marker, to: right.lowerBound..<end)

            delimiters[opener].range = left.lowerBound..<start
            delimiters[closer].range = end..<right.upperBound
            // What lies in between can no longer be paired with anything outside.
            delimiters.removeSubrange((opener + 1)..<closer)
            closer = opener + 1
            if delimiters[closer].range.isEmpty { delimiters.remove(at: closer) }
            if delimiters[opener].range.isEmpty {
                delimiters.remove(at: opener)
                closer -= 1
            }
        }
    }

    private func matches(_ opener: Delimiter, _ closer: Delimiter) -> Bool {
        guard opener.canOpen, opener.character == closer.character else { return false }
        // As in `*a**b*`: the inner run does not end the emphasis.
        let isAmbiguous = (opener.canClose || closer.canOpen) && (opener.length + closer.length) % 3 == 0
        return !isAmbiguous || (opener.length % 3 == 0 && closer.length % 3 == 0)
    }
}

/// What matters about the characters next to a delimiter.
private enum CharacterKind {
    case space, punctuation, other

    init(at index: Int, in characters: [UInt16]) {
        self.init(String(decoding: characters[index...].prefix(2), as: UTF16.self).unicodeScalars.first!)
    }

    init(before index: Int, in characters: [UInt16]) {
        self.init(String(decoding: characters[..<index].suffix(2), as: UTF16.self).unicodeScalars.last!)
    }

    private init(_ scalar: Unicode.Scalar) {
        switch scalar.properties.generalCategory {
        case .spaceSeparator, .control, .lineSeparator, .paragraphSeparator:
            self = .space
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation,
             .finalPunctuation, .otherPunctuation, .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
            self = .punctuation
        default:
            self = .other
        }
    }
}

private extension UInt16 {
    static let tab: UInt16 = 0x09
    static let space: UInt16 = 0x20
    static let hash: UInt16 = 0x23
    static let closingParenthesis: UInt16 = 0x29
    static let asterisk: UInt16 = 0x2A
    static let plus: UInt16 = 0x2B
    static let dash: UInt16 = 0x2D
    static let period: UInt16 = 0x2E
    static let greaterThan: UInt16 = 0x3E
    static let backslash: UInt16 = 0x5C
    static let underscore: UInt16 = 0x5F
    static let backtick: UInt16 = 0x60
    static let tilde: UInt16 = 0x7E

    var isSpace: Bool { self == .space || self == .tab }
    var isDigit: Bool { 0x30...0x39 ~= self }

    var isASCIIPunctuation: Bool {
        switch self {
        case 0x21...0x2F, 0x3A...0x40, 0x5B...0x60, 0x7B...0x7E: true
        default: false
        }
    }
}
