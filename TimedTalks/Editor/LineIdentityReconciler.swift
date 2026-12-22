import Foundation

/// Keeps the ID and timestamp of every line with its text while the text is edited.
///
/// Belongs to one note, since it remembers the lines that were removed and the steps to undo.
struct LineIdentityReconciler {
    enum Origin: Sendable {
        case edit, undo, redo
    }

    /// A change of the timestamp of one line, to undo and redo it.
    struct TimestampChange: Equatable, Sendable {
        fileprivate var number: Int
        fileprivate var lineID: NoteLine.ID
        let before: TalkTimestamp?
        let after: TalkTimestamp?
    }

    /// The change of the lines made by one edit, for undo and redo.
    private struct Step {
        var index: Int
        var before: [NoteLine]
        var after: [NoteLine]
        /// The number of the `TimestampChange`, or `nil` if the text was edited.
        var timestampChange: Int?

        var reversed: Step {
            Step(index: index, before: after, after: before, timestampChange: timestampChange)
        }
        var changeInLength: Int { after.textLength - before.textLength }

        func apply(to lines: inout [NoteLine]) {
            lines.replaceSubrange(index..<(index + before.count), with: after)
        }
    }

    /// A line with a timestamp that is no longer in the note, for cutting and pasting.
    private struct RemovedLine {
        var line: NoteLine
        var above: String?
        var below: String?
    }

    private static let maximumSteps = 5000
    private static let maximumRemovedLines = 200

    private var undoSteps: [Step] = []
    private var redoSteps: [Step] = []
    private var lastTimestampChange = 0
    /// The line removed last comes last.
    private var removedLines: [RemovedLine] = []

    /// Applies an edit of the text to the lines. `text` is the whole text after the edit.
    ///
    /// If the edit does not lead from the lines to `text`, which should not occur, the lines are
    /// compared with the text instead.
    mutating func update(_ lines: inout [NoteLine], with edit: TextEdit, to text: String, origin: Origin = .edit) {
        // Not a step: undoing several edits at once stops at the first text that matches, so a step
        // without a change could be left behind, and redo would no longer fit.
        guard !lines.haveText(text) else { return }
        let old = lines
        let isKnown = origin != .edit
            && returnToKnownState(&lines, length: text.utf16.count, origin: origin) { step, candidate in
                step.timestampChange == nil && candidate.haveText(text)
            }
        if !isKnown {
            let step = Self.step(for: edit, in: old, removedLines: removedLines, text: text)
                ?? Self.step(from: old, to: text.linesAtNewlines, removedLines: removedLines)
            step.apply(to: &lines)
            addUndoStep(step)
            redoSteps = []
        }
        rememberRemovedLines(from: old, to: lines)
    }

    /// Changes the timestamp of one line. The change is a step like an edit of the text, because
    /// undoing an edit brings back the lines as they were before it, with their timestamps.
    ///
    /// Returns `nil` if there is no such line or it has this timestamp already.
    mutating func setTimestamp(
        _ timestamp: TalkTimestamp?, of lineID: NoteLine.ID, in lines: inout [NoteLine]
    ) -> TimestampChange? {
        guard let line = lines.first(where: { $0.id == lineID }), line.timestamp != timestamp else { return nil }
        lastTimestampChange += 1
        let change = TimestampChange(
            number: lastTimestampChange, lineID: lineID, before: line.timestamp, after: timestamp)
        addTimestampStep(timestamp, of: lineID, in: &lines, change: change.number)
        redoSteps = []
        return change
    }

    /// Undoes or redoes a change of a timestamp.
    mutating func revert(_ change: TimestampChange, in lines: inout [NoteLine], origin: Origin) {
        let old = lines
        let isKnown = returnToKnownState(&lines, length: lines.fullLength, origin: origin) { step, candidate in
            step.timestampChange == change.number && candidate.haveSameText(as: old)
        }
        guard !isKnown else { return }
        // Out of order with the edits of the text, which should not occur. It is added as another
        // step, so that the steps before it still fit together.
        addTimestampStep(origin == .undo ? change.before : change.after, of: change.lineID, in: &lines, change: 0)
    }

    private mutating func addTimestampStep(
        _ timestamp: TalkTimestamp?, of lineID: NoteLine.ID, in lines: inout [NoteLine], change: Int
    ) {
        guard let index = lines.firstIndex(where: { $0.id == lineID }) else { return }
        var line = lines[index]
        line.timestamp = timestamp
        let step = Step(index: index, before: [lines[index]], after: [line], timestampChange: change)
        step.apply(to: &lines)
        addUndoStep(step)
    }

    private mutating func addUndoStep(_ step: Step) {
        undoSteps.append(step)
        if undoSteps.count > Self.maximumSteps { undoSteps.removeFirst(Self.maximumSteps / 10) }
    }

    /// Compares the lines with a new text when it is not known what was edited.
    static func lines(_ lines: [NoteLine], updatedTo texts: [String]) -> [NoteLine] {
        var result = lines
        step(from: lines, to: texts, removedLines: []).apply(to: &result)
        return result
    }

    // MARK: - Undo and redo

    /// Undo and redo lead back to a text that was there before, so its lines are taken from there.
    /// One undo can revert several edits, since the system groups them.
    ///
    /// `isTarget` gets the step that was reverted last and the lines after that. It is only asked if
    /// their text has the given UTF-16 length.
    private mutating func returnToKnownState(
        _ lines: inout [NoteLine], length: Int, origin: Origin, where isTarget: (Step, [NoteLine]) -> Bool
    ) -> Bool {
        let steps = origin == .undo ? undoSteps : redoSteps
        var candidate = lines
        var candidateLength = lines.fullLength
        for (count, step) in steps.reversed().enumerated() {
            let step = origin == .undo ? step.reversed : step
            guard step.index + step.before.count <= candidate.count else { return false }
            step.apply(to: &candidate)
            candidateLength += step.changeInLength + step.after.count - step.before.count
            guard candidateLength == length, isTarget(step, candidate) else { continue }

            lines = candidate
            let moved = steps.suffix(count + 1).reversed()
            if origin == .undo {
                undoSteps.removeLast(count + 1)
                redoSteps += moved
            } else {
                redoSteps.removeLast(count + 1)
                undoSteps += moved
            }
            return true
        }
        return false
    }

    // MARK: - Removed lines

    private mutating func rememberRemovedLines(from old: [NoteLine], to new: [NoteLine]) {
        // Typing inside of a line.
        guard old.count != new.count || zip(old, new).contains(where: { $0.id != $1.id }) else { return }
        let present = Set(new.map(\.id))
        removedLines.removeAll { present.contains($0.line.id) }

        let known = Set(old.map(\.id))
        // A line that was joined with this one has handed its timestamp over.
        let unchanged = Dictionary(old.map { ($0.id, $0.timestamp) }) { first, _ in first }
        var handedOver = new.filter { known.contains($0.id) && $0.timestamp != nil && unchanged[$0.id] == .some(nil) }
            .map(\.timestamp)
        var added = 0
        for (index, line) in old.enumerated() where line.timestamp != nil && !present.contains(line.id) {
            if let match = handedOver.firstIndex(of: line.timestamp) {
                handedOver.remove(at: match)
                continue
            }
            removedLines.append(RemovedLine(
                line: line, above: index > 0 ? old[index - 1].text : nil,
                below: index + 1 < old.count ? old[index + 1].text : nil))
            added += 1
        }
        // Everything removed by one edit stays together.
        let excess = removedLines.count - max(Self.maximumRemovedLines, added)
        if excess > 0 { removedLines.removeFirst(excess) }
    }

    // MARK: - Edits

    /// `nil` if the edit does not lead to `text`.
    private static func step(
        for edit: TextEdit, in lines: [NoteLine], removedLines: [RemovedLine], text: String
    ) -> Step? {
        guard let start = lines.position(at: edit.range.lowerBound),
              let end = lines.position(at: edit.range.upperBound) else { return nil }
        let old = lines[start.line...end.line]
        let head = Array(old.first!.text.utf16.prefix(start.offset))
        let tail = Array(old.last!.text.utf16.dropFirst(end.offset))
        let texts = String(decoding: head + Array(edit.replacement.utf16) + tail, as: UTF16.self).linesAtNewlines

        var matching = Matching(old: Array(old), texts: texts)
        matching.above = start.line > 0 ? lines[start.line - 1].text : nil
        matching.below = end.line + 1 < lines.count ? lines[end.line + 1].text : nil
        matching.keepEdges(headSurvives: !head.isEmpty, tailSurvives: !tail.isEmpty)
        matching.keepText(removedLines: removedLines)
        if tail.isEmpty { matching.keepFirstLine() }

        let step = Step(index: start.line, before: Array(old), after: matching.result)
        var result = lines
        step.apply(to: &result)
        return result.haveText(text) ? step : nil
    }

    /// Pairs the lines in order where the texts differ.
    private static func step(from lines: [NoteLine], to texts: [String], removedLines: [RemovedLine]) -> Step {
        let common = min(lines.count, texts.count)
        var head = 0
        while head < common, lines[head].text.hasSameCharacters(as: texts[head]) { head += 1 }
        var tail = 0
        while tail < common - head,
              lines[lines.count - 1 - tail].text.hasSameCharacters(as: texts[texts.count - 1 - tail]) { tail += 1 }

        let old = Array(lines[head..<(lines.count - tail)])
        var matching = Matching(old: old, texts: Array(texts[head..<(texts.count - tail)]))
        matching.above = head > 0 ? lines[head - 1].text : nil
        matching.below = tail > 0 ? lines[lines.count - tail].text : nil
        matching.keepText(removedLines: removedLines)
        matching.keepOrder()
        return Step(index: head, before: old, after: matching.result)
    }

    // MARK: - Matching

    /// Finds out which of the old lines each new text belongs to.
    private struct Matching {
        let old: [NoteLine]
        let texts: [String]
        /// The unchanged lines around the edit.
        var above: String?
        var below: String?

        private var assigned: [NoteLine?]
        private var isLeft: [Bool]

        init(old: [NoteLine], texts: [String]) {
            self.old = old
            self.texts = texts
            assigned = Array(repeating: nil, count: texts.count)
            isLeft = Array(repeating: true, count: old.count)
        }

        /// What is not assigned is new.
        var result: [NoteLine] {
            zip(assigned, texts).map { line, text in
                line.map { NoteLine(id: $0.id, text: text, timestamp: $0.timestamp) } ?? NoteLine(text: text)
            }
        }

        private mutating func assign(_ oldIndex: Int, to newIndex: Int) {
            assigned[newIndex] = old[oldIndex]
            isLeft[oldIndex] = false
        }

        /// The first and the last line, of which a part may be outside of the edited range.
        mutating func keepEdges(headSurvives: Bool, tailSurvives: Bool) {
            let lastOld = old.count - 1, lastNew = texts.count - 1
            if old.count == 1 {
                if lastNew == 0 || headSurvives {
                    assign(0, to: 0)
                } else if tailSurvives {
                    // A line break at the very start of a line adds a blank line above it.
                    assign(0, to: lastNew)
                }
                return
            }

            // A line that was blank already does not count as removed.
            let firstStays = headSurvives || old[0].text.isEmpty
            let lastStays = tailSurvives || old[lastOld].text.isEmpty
            if lastNew > 0 {
                if firstStays { assign(0, to: 0) }
                if lastStays { assign(lastOld, to: lastNew) }
                return
            }

            if headSurvives {
                assign(0, to: 0)
            } else if tailSurvives {
                assign(lastOld, to: 0)
            } else if let same = old.firstIndex(where: {
                !$0.text.isEmpty && $0.text.hasSameCharacters(as: texts[0])
            }) {
                assign(same, to: 0)
            } else if !firstStays, lastStays, texts[0].isEmpty {
                assign(lastOld, to: 0)
            } else {
                assign(0, to: 0)
            }

            // All that stays is one line now, which takes over a timestamp if it has none.
            if assigned[0]?.timestamp == nil {
                let onlyLineBreaksRemoved = firstStays && lastStays && old[1..<lastOld].allSatisfy(\.text.isEmpty)
                let joined = onlyLineBreaksRemoved
                    ? old : (firstStays ? [old[0]] : []) + (lastStays ? [old[lastOld]] : [])
                assigned[0]?.timestamp = joined.lazy.compactMap(\.timestamp).first
            }
        }

        /// Lines whose text is still there or comes back, for example with a rewritten paragraph
        /// or when pasting lines that were cut before.
        mutating func keepText(removedLines: [RemovedLine]) {
            guard assigned.contains(where: { $0 == nil }) else { return }

            var next = 0
            for index in old.indices where isLeft[index] && !old[index].text.isEmpty {
                if let match = texts.indices[next...].first(where: {
                    assigned[$0] == nil && texts[$0].hasSameCharacters(as: old[index].text)
                }) {
                    assign(index, to: match)
                    next = match + 1
                }
            }

            restore(removedLines)
            guard old.indices.contains(where: { isLeft[$0] && old[$0].timestamp != nil }) else { return }

            // Slightly changed, as by a spelling correction of the whole paragraph.
            let words = texts.map(\.words)
            next = 0
            for index in old.indices {
                if !isLeft[index] {
                    if let match = assigned.firstIndex(where: { $0?.id == old[index].id }) {
                        next = max(next, match + 1)
                    }
                } else if old[index].timestamp != nil {
                    let oldWords = old[index].text.words
                    let limit = nextAssignedOldLine(after: index)
                    let candidates = (next..<max(next, limit)).filter { assigned[$0] == nil }
                        .map { (index: $0, similarity: oldWords.similarity(to: words[$0])) }
                    if let best = candidates.max(by: { $0.similarity < $1.similarity }), best.similarity > 0.5 {
                        assign(index, to: best.index)
                        next = best.index + 1
                    }
                }
            }
        }

        /// The new index of the closest old line below that is already assigned.
        private func nextAssignedOldLine(after index: Int) -> Int {
            for line in old[(index + 1)...] {
                if let match = assigned.firstIndex(where: { $0?.id == line.id }) { return match }
            }
            return texts.count
        }

        /// Lines with the same neighbours as before come first, then the ones removed last.
        private mutating func restore(_ removedLines: [RemovedLine]) {
            guard !removedLines.isEmpty else { return }
            var isAvailable = Array(repeating: true, count: removedLines.count)
            for neighbours in [2, 1, 0] {
                for newIndex in texts.indices where assigned[newIndex] == nil {
                    let text = texts[newIndex]
                    // Blank lines are all the same, so they need a neighbour to be recognised, and
                    // a single line break is just a new line.
                    if text.isEmpty, neighbours == 0 || texts.count < 3 { continue }
                    let lineAbove = newIndex > 0 ? texts[newIndex - 1] : above
                    let lineBelow = newIndex + 1 < texts.count ? texts[newIndex + 1] : below
                    let match = removedLines.indices.last {
                        let removed = removedLines[$0]
                        let same = (removed.above == lineAbove ? 1 : 0) + (removed.below == lineBelow ? 1 : 0)
                        return isAvailable[$0] && same >= neighbours && removed.line.text.hasSameCharacters(as: text)
                    }
                    if let match {
                        isAvailable[match] = false
                        assigned[newIndex] = removedLines[match].line
                    }
                }
            }
        }

        /// Without any text left, the first new line takes the place of the first line.
        mutating func keepFirstLine() {
            guard isLeft[0] else { return }
            if assigned[0] == nil {
                assign(0, to: 0)
            } else if old[0].text.isEmpty, texts.last!.isEmpty, assigned.last! == nil {
                // Lines were inserted above a blank line.
                assign(0, to: texts.count - 1)
            }
        }

        /// Pairs the remaining lines between those that are already assigned.
        mutating func keepOrder() {
            var next = 0
            for index in old.indices {
                if let match = assigned.firstIndex(where: { $0?.id == old[index].id }) {
                    next = max(next, match + 1)
                } else if next < texts.count, assigned[next] == nil {
                    assign(index, to: next)
                    next += 1
                }
            }
        }
    }
}

// MARK: - Text

private extension [NoteLine] {
    /// UTF-16 length without the line breaks.
    var textLength: Int { reduce(0) { $0 + $1.text.utf16.count } }

    /// UTF-16 length of the whole text.
    var fullLength: Int { textLength + count - 1 }

    func haveSameText(as other: [NoteLine]) -> Bool {
        count == other.count && zip(self, other).allSatisfy { $0.text.hasSameCharacters(as: $1.text) }
    }

    /// The line and the offset inside of it, or `nil` behind the end.
    func position(at offset: Int) -> (line: Int, offset: Int)? {
        guard offset >= 0 else { return nil }
        var rest = offset
        for (index, line) in enumerated() {
            let length = line.text.utf16.count
            if rest <= length { return (index, rest) }
            rest -= length + 1
        }
        return nil
    }

    func haveText(_ text: String) -> Bool {
        var rest = text.utf8[...]
        for (index, line) in enumerated() {
            if index > 0, rest.popFirst() != 10 { return false }
            let part = rest.prefix(line.text.utf8.count)
            guard part.elementsEqual(line.text.utf8) else { return false }
            rest = rest[part.endIndex...]
        }
        return rest.isEmpty
    }
}

private extension String {
    /// Split at `\n` only. Other line breaks are still there right after an edit, and are replaced
    /// by an edit of their own.
    var linesAtNewlines: [String] {
        utf8.split(separator: 10, omittingEmptySubsequences: false).map { String(Substring($0)) }
    }

    var words: [Substring: Int] {
        split { !$0.isLetter && !$0.isNumber }.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }
}

private extension [Substring: Int] {
    /// The share of words both have in common, from 0 to 1.
    func similarity(to other: Self) -> Double {
        let total = values.reduce(0, +) + other.values.reduce(0, +)
        guard total > 0 else { return 0 }
        let common = reduce(0) { $0 + Swift.min($1.value, other[$1.key] ?? 0) }
        return 2 * Double(common) / Double(total)
    }
}
