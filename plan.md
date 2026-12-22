# TimedTalks — Implementation Plan

TimedTalks is a Markdown notes app for iPhone and iPad. Notes are edited like in the iOS Notes app,
each line can carry an optional timestamp in minutes, and a presenter mode auto-scrolls a note so
that timestamped lines reach the upper third of the screen at their scheduled time.

## Goals

- Note management like iOS Notes: list of notes, create, edit, delete, autosave, on iPhone and iPad.
- Note bodies are plain Markdown.
- A timestamp in minutes can be attached to any line from a gutter next to the line.
- Presenter mode scrolls a note in sync with elapsed time, interpolated smoothly between timestamped
  lines, and adapts to manual scrolling without persisting those corrections.
- SwiftUI, iOS 18+, Swift 6, Swift Testing. The app stays in the existing `TimedTalks/` and
  `TimedTalksTests/` folders, which the Xcode project picks up automatically.

## Out of scope for the first version

Search, folders/tags, iCloud sync, sharing/collaboration, attachments, handwriting, rich-text
formatting toolbar, Markdown file export/import, Recently Deleted, watchOS/macOS/visionOS.

## Key decisions

| Area | Decision | Why |
| --- | --- | --- |
| Editor | Custom editor wrapping `UITextView` (TextKit) in a `UIViewRepresentable`, not SwiftUI `TextEditor` | A gutter aligned to source lines needs line geometry; the focused line needs caret tracking; presenter mode needs direct `contentOffset` control and `UIScrollViewDelegate` hooks that SwiftUI views do not expose. |
| Line identity | Every line has a stable `UUID` and its text and timestamp live in the note model; the text view's string mirrors the model | Timestamps must stay attached to a line while other lines are inserted, split, joined, or deleted. Stable IDs make that precise. |
| Persistence | One JSON file per note under `Application Support`, behind a `NotesRepository` protocol | The document is a structured line list with per-line metadata; JSON round-trips that exactly, is trivially testable with a temp directory, and keeps a later move to SwiftData/CloudKit or Markdown file export open. |
| Presenter scrolling | Reuse the same text view read-only; a `CADisplayLink` drives `contentOffset` | Per-frame control, exact line offsets from the layout manager, and easy detection of manual scrolling versus programmatic scrolling. |
| Presenter interpolation | Monotone cubic Hermite (PCHIP) through timestamp anchors | Smooth, continuous velocity; passes through every anchor exactly and never overshoots or scrolls backwards. |
| Manual scroll in presenter | Rebase the schedule by shifting the session's timestamps in memory | Matches the intended mental model: the scroll position the user leaves becomes "now", and the gaps to upcoming timestamps are preserved. The note itself is never modified. |

## Data model

```swift
struct Note: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var createdAt: Date
    var modifiedAt: Date
    var lines: [NoteLine]

    /// First non-empty line with Markdown markers stripped, truncated; "New Note" if none.
    var title: String { ... }
    /// Preview text for the note list, excluding timestamps.
    var preview: String { ... }
    var markdown: String { lines.map(\.text).joined(separator: "\n") }
}

struct NoteLine: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var text: String
    var timestamp: TalkTimestamp?
}

struct TalkTimestamp: Codable, Hashable, Sendable, Comparable {
    var minutes: Double          // finite, >= 0; 2.5 means 2 min 30 s
    var seconds: TimeInterval { minutes * 60 }
}
```

- A document always contains at least one line. `"a\n"` is two lines, so the line list and the
  newline-separated text always have the same count.
- Timestamps are metadata, never embedded in the Markdown text, so the note remains clean Markdown
  and timestamps can be added/removed without touching the text or undo history.

### Persistence format

`Application Support/TimedTalks/Notes/<uuid>.json`, written atomically:

```json
{
  "schemaVersion": 1,
  "id": "…",
  "createdAt": "2026-12-21T10:00:00Z",
  "modifiedAt": "2026-12-21T10:05:00Z",
  "lines": [
    { "id": "…", "text": "# Intro", "timestamp": null },
    { "id": "…", "text": "Say hello", "timestamp": 0.5 }
  ]
}
```

- Dates are ISO 8601. `schemaVersion` allows migrations later.
- A file that fails to decode is skipped and logged, never fatal; the rest of the notes still load.
- `NotesRepository` (`loadAll()`, `save(_:)`, `delete(id:)`) is implemented by an actor
  `FileNotesRepository(directory:)`; tests inject a temporary directory.

## Architecture and file layout

```
TimedTalks/
  App/
    TimedTalksApp.swift
    RootView.swift                NavigationSplitView (iPhone: stack, iPad: sidebar + detail)
  Models/
    Note.swift                    Note, NoteLine, title/preview/markdown derivation
    TalkTimestamp.swift           minutes value, formatting, parsing, validation
  Storage/
    NotesRepository.swift
    FileNotesRepository.swift
    NotesStore.swift              @MainActor @Observable: notes list, selection, debounced saves
  NotesList/
    NotesListView.swift
    NoteRowView.swift
  Editor/
    NoteEditorScreen.swift        SwiftUI host: toolbar, editor, gutter overlay, timestamp popover
    NoteEditorModel.swift         working copy of a note, timestamp edits, line reconciliation
    LineIdentityReconciler.swift  pure text-change -> line ID/timestamp remapping
    MarkdownTextView.swift        UIViewRepresentable over UITextView (editing and presenting)
    EditorCoordinator.swift       UITextView delegates: caret line, geometry reporting, edits
    LineGeometry.swift            line ranges <-> content-space rects, focused line, target offsets
    GutterOverlay.swift           SwiftUI chips and add button positioned from reported geometry
    TimestampPopover.swift        add/edit/remove minutes
    MarkdownStyler.swift          line-based Markdown styling for editor and presenter
  Presenter/
    PresenterScreen.swift         full-screen view + top bar (elapsed time, Done)
    PresenterController.swift     clock, display link, scroll delegation, lifecycle
    PresentationTimeline.swift    pure schedule math (anchors, PCHIP, evaluation, inversion, rebase)
    PresenterSession.swift        snapshot of note + in-memory shifted timestamps
TimedTalksTests/
  LineIdentityReconcilerTests.swift
  MarkdownStylerTests.swift
  NotesStoreTests.swift
  PresentationTimelineTests.swift
  PresenterSessionTests.swift
  TalkTimestampTests.swift
```

State flow: `NotesStore` owns the loaded notes and is the source of truth. `NoteEditorModel` edits the
selected note in the store in memory on every change; disk writes are debounced (~0.4 s) and flushed
on note switch, view disappearance and `scenePhase` changes. Timestamp add/edit/remove are immediate
edits in the model and go through the same save path. Presenter mode receives an immutable snapshot
plus its own copy of the timestamps and never writes back.

## Feature specifications

### Note list and navigation (iOS Notes as reference)

- Root `NavigationSplitView`: sidebar list on iPad, collapsed stack on iPhone. Selecting a note shows
  the editor; creating a note selects it and focuses the editor.
- List ordered by `modifiedAt` descending. Row shows title, a muted preview snippet, and the modified
  date. Empty state when there are no notes.
- "New note" button in the toolbar creates a blank note. An untouched blank note (no text, no
  timestamps) is discarded when leaving it, like iOS Notes does for a new empty note.
- Delete via swipe action / context menu, guarded by a confirmation dialog. Deleting the selected note
  returns to the list (iPhone) or an empty detail placeholder (iPad).
- Search and folders are intentionally not part of the first version.

### Editor and line identity

The editor edits the note's Markdown source in a `UITextView` inside the SwiftUI screen.

- The model's `lines` and the text view's string stay in sync. Normal typing flows view → coordinator
  → reconciler → model; `updateUIView` must never reassign `textView.text` while typing (only when the
  selected note changes). Text styling is applied through `textStorage` attributes without changing
  characters.
- Line-level edits are reconciled in `LineIdentityReconciler` from the exact replaced range and
  replacement text:
  - Typing inside a line keeps the line's ID and timestamp.
  - Pressing Return splits a line; the first resulting line keeps the old ID and timestamp, the new
    line gets a new ID and no timestamp.
  - Joining lines (deleting a newline) keeps the first line's ID and uses the first timestamp found
    in document order (first line's, otherwise the second line's).
  - Replacing a range spanning several lines keeps the first line's ID for the first resulting line;
    other resulting lines get new IDs. Timestamps of removed lines are dropped but cached by text
    and neighbour in a small "recently removed" list so an undo that restores a deleted line restores
    its timestamp.
  - Any text change not described by an edit (undo/redo, programmatic changes) goes through a diff
    reconciliation that pairs old and new lines in order and applies the same rules best-effort.
- `MarkdownStyler` styles the source while editing: headings, emphasis, inline code, fenced code
  blocks, list markers, block quotes and rules get typographic styling; syntax markers remain visible
  but muted. Styling runs per changed line, not over the whole document, to keep long notes fluid.
- The editor scrolls the caret into view as usual (keyboard avoidance via the standard text view
  behaviour inside SwiftUI's safe area).

### Gutter and timestamps

- Left gutter (48 pt; text container inset left 56 pt so text never runs under it). A SwiftUI overlay
  draws gutter items from geometry the coordinator reports: for each visible source line its rect in
  the scroll view's coordinate space, recomputed on text change, layout change, selection change and
  scroll (throttled to visible lines plus one line of buffer).
- Focused line = the line containing the caret's active end (`textViewDidChangeSelection`); if the
  selection spans lines, the line of the end of the selection. The gutter is only interactive while
  the text view is first responder.
- Gutter content:
  - Focused line, no timestamp: add button (clock/plus icon, ≥ 44×44 pt hit area).
  - Focused line, has timestamp: timestamp chip showing e.g. `2.5 min`, tap opens the popover.
  - Non-focused timestamped lines: their timestamp chip in a secondary style (tap focuses that line
    and opens the popover). *Default choice so the speaker can see the timing while writing; see open
    questions.*
- The popover, anchored to the chip or add button (`.presentationCompactAdaptation(.popover)` so it
  stays a popover on iPhone; falls back to a small sheet if the keyboard makes a popover impractical
  on small screens):
  - Minutes text field with a decimal number pad, locale-aware decimal separator, initial value
    selected for direct typing. Prefill when adding: timestamp of the nearest timestamped line above,
    otherwise `0`.
  - ±1 minute steppers next to the field.
  - Save/Add button disabled while the value is not a finite number ≥ 0; inline validation message.
  - "Remove timestamp" destructive button when editing an existing timestamp.
  - Accessibility labels with the line number and value; chips remain reachable with Dynamic Type
    (cap the gutter font scaling).
- Timestamp display/parsing lives in `TalkTimestamp` with unit tests: trims trailing zeros
  (`2`, `2.5`), rejects negative/NaN/empty input.

### Presenter mode

Entered from a Present button in the editor toolbar. Full-screen view with a slim top bar (elapsed
time `mm:ss`, Done) and the note rendered read-only in the shared text view; no gutter, no keyboard,
no editing. Entering takes a snapshot: original line timestamps plus a session copy that presenter
mode may adjust.

#### Rendering

- The presenter shows rendered Markdown rather than source: headings larger/bold, emphasis with
  fonts, inline code and fenced blocks monospaced, list and quote markers styled/indented. Markup
  characters are hidden, but the line count stays 1:1 with the source lines so line indices, geometry
  and timestamps map directly.
- Supported subset (line renderer): ATX headings, emphasis/strong/strikethrough, inline code, fenced
  code blocks, unordered/ordered list items, block quotes, thematic breaks. Full CommonMark is not a
  goal; switching to `swift-markdown` later only touches `MarkdownStyler`.

#### Schedule math (`PresentationTimeline`, pure and unit-tested)

Let $H$ be the viewport height, $C$ the content height, $M = \max(0, C - H)$ the maximum content
offset (all in points; insets accounted for). For a timestamped line $\ell$ with content-space top
$y_\ell$ and height $h_\ell$, its anchor offset is its vertical center placed one third down the
screen, clamped to the scrollable range:

$$p_\ell = \operatorname{clamp}\!\left(y_\ell + \tfrac{h_\ell}{2} - \tfrac{H}{3},\; 0,\; M\right)$$

Anchors are $(t_k, p_k)$ with $t_k = 60 \cdot \text{minutes}_\ell$ in document order. An implicit
start anchor $(0, 0)$ represents the top of the note at presenter start. Anchors are normalised to be
monotone: timestamps are expected to increase down the note; if they do not, anchors are sorted by
time and positions are clamped to be non-decreasing (so the view never scrolls backwards). Timestamps
duplicated at the same time collapse to the lowest line's position.

The base curve $Y_{\text{base}}(t)$ is monotone cubic Hermite (PCHIP) interpolation through the
anchors, constant before the first and after the last anchor. It hits every anchor exactly, has
continuous velocity, and never overshoots. `offset(at:)` and `invert(offset:)` (binary search on the
monotone curve) are pure functions; presenter sessions evaluate the base curve with a cumulative
time shift as described below.

#### Driving the scroll

- Presenter starts at offset 0 with elapsed time 0. A `CADisplayLink` on the main run loop in
  `.common` mode evaluates `offset(at: elapsed)` each frame and sets `contentOffset` directly
  (`animated: false`). The clock is injectable so tests can drive time deterministically.
- Elapsed time uses a monotonic clock (`ContinuousClock`) and starts when the presenter view appears.

#### Manual scrolling

The user may scroll at any time; the display link stops writing offsets while the user interacts
(`scrollViewWillBeginDragging`), the clock keeps running, and the system's deceleration runs
untouched. When the scroll view comes to rest (`scrollViewDidEndDragging(willDecelerate:)` or
`scrollViewDidEndDecelerating` with neither dragging nor decelerating), the session rebases by
adjusting its in-memory timestamps:

- The session keeps the note's anchors and a single cumulative time shift $\delta$ (initially 0).
  A line's effective timestamp is $t_k + \delta$, so the presented offset at elapsed time $e$ is
  $Y_{\text{base}}(e - \delta)$: shifting all timestamps by the same amount translates the base curve
  in time without changing its shape.
- At rest, capture the offset $y^*$ and elapsed time $t^*$. If $y^*$ lies in the curve's position
  range, find $s$ with $Y_{\text{base}}(s) = y^*$ by inversion and set $\delta = t^* - s$. The position
  the user left is now exactly where the schedule is at "now", and every upcoming timestamped line
  keeps its interval relative to that position: scrolling ahead moves upcoming timestamps earlier,
  scrolling back pushes them later. This works in both directions, including back to the top
  ($s = 0$).
- Lines whose effective time is now in the past are simply behind the current position. If the user
  scrolled below the last anchor's position ($y^* > p_{\text{last}}$), nothing is scheduled below, so
  the view is held at $y^*$ until the next manual scroll; scrolling back into the curve's range
  rebases normally.

The adjusted timestamps live only in the presenter session (base anchors plus the session shift);
leaving presenter mode discards them and the stored note keeps the original timestamps. Re-entering
presenter mode starts again from the stored values with $\delta = 0$.

#### Top bar touch and other details

- The presenter scroll view sets `scrollsToTop = false` (and its delegate returns `false` from
  `scrollViewShouldScrollToTop`) so tapping the status bar does not jump to the top, as it normally
  would. The custom top bar's Done button and elapsed clock live above the text view and are not part
  of the scroll view.
- Rotation, Split View resizing or Dynamic Type changes during presenting recompute line anchors and
  rebase at the current resting position so the view does not jump or fight the user.
- Notes without any timestamps can still be presented; the view simply stays at the top with no
  autoscroll.
- Exiting presenter returns to the editor with the note unchanged.

## Milestones

### M1 — Notes core

- `Note`/`NoteLine`/`TalkTimestamp` models, `FileNotesRepository`, `NotesStore` with debounced saves.
- `RootView` with `NavigationSplitView`, `NotesListView`, row view, empty state, create/delete/
  confirmation, empty-note discard, basic plain-text editor (`TextEditor` acceptable for this step).
- Unit tests: repository round-trip/delete/corrupt file, store ordering and flush, title/preview
  derivation.

**Done when:** notes can be created, edited, deleted and survive relaunch on iPhone and iPad.

### M2 — Custom Markdown editor

- Replace `TextEditor` with `MarkdownTextView` + `EditorCoordinator` + `LineGeometry`.
- Implement `MarkdownStyler` for the editor subset and wire styling to changed lines.
- Implement `LineIdentityReconciler` with all edit/join/split/undo rules and tests.
- Guardrails: never reset text while editing, styling does not touch characters or undo history.

**Done when:** editing feels the same as M1, line IDs are tracked correctly across edits, styling
renders, and reconciler tests pass.

### M3 — Gutter and timestamps

- `NoteEditorModel` timestamp operations, `GutterOverlay` positioned from coordinator geometry,
  focused-line tracking, add button, chips, `TimestampPopover` add/edit/remove with validation.
- Persistence of timestamps through the release mechanism, `TalkTimestamp` parsing/formatting tests,
  accessibility labels.

**Done when:** timestamps can be added, edited and removed on any line, stay attached through edits
and relaunch, and only the focused line offers the add button. Unit tests pass.

### M4 — Presenter mode

- `PresentationTimeline` (anchors, PCHIP, `offset(at:)`, `invert(offset:)`, rebase) with tests
  covering anchors, uniform spacing, irregular spacing, clamping, duplicates, out-of-order input,
  rebase forward/backward/past end and preservation of gaps.
- `PresenterSession` with session-only timestamp shifts; test that exiting leaves the note unchanged.
- `PresenterController`: injectable clock, display link loop, manual-scroll detection and rebase,
  `scrollsToTop` suppression, geometry-change handling.
- `PresenterScreen` with rendered Markdown, elapsed clock and Done button; Present button in editor
  toolbar; presenter rendering shares `MarkdownStyler`.

**Done when:** presenter mode places each timestamped line's center one third down the screen at its
time with smooth interpolation, manual scrolling ahead/behind adjusts upcoming timing smoothly,
status bar taps do not scroll to top, and exit restores the original note/timestamps.

### M5 — Polish and QA

- iPad layout refinements, keyboard/caret visibility, dynamic type, accessibility audit of gutter and
  popover, long-note performance check, corrupt-note handling surfaced in UI, README usage notes.
- Manual QA checklist run on iPhone and iPad simulators/devices.

## Testing and QA

Automated (`TimedTalksTests`, Swift Testing; run via `xcodebuild test -scheme TimedTalks`):

- `TalkTimestampTests`: formatting, locale decimal parsing, validation, comparison.
- `LineIdentityReconcilerTests`: typing, split, join, multi-line replace/paste, delete, undo restore.
- `NotesStoreTests`: create/delete/order, debounce and flush, reload after restart.
- `MarkdownStylerTests`: editor styling keeps source characters; presenter rendering hides markers,
  keeps line count, styles blocks.
- `PresentationTimelineTests`: exact anchor hits, monotone PCHIP values, clamping, start/end hold,
  duplicates, out-of-order normalisation, inversion round-trips, rebase cases (forward, backward, to
  top, past end) and gap preservation.
- `PresenterSessionTests`: timestamp shifts are session-only; note snapshot unchanged after exit.

Manual QA checklist (iPhone and iPad):

- Create, edit, switch, delete notes; autosave survives app relaunch and backgrounding.
- Gutter add button appears only on the focused line and moves with the caret; popover add/edit/
  remove; invalid input rejected; keyboard does not hide the field.
- Timestamps stay on the right lines when inserting above, splitting, joining, pasting and deleting.
- Presenter: smooth motion between lines, correct arrival in the upper third, rotation keeps position,
  manual scroll forward/back then resume, top status-bar tap does not jump to top, Done exits without
  changing timestamps, re-entering starts from original values.

## Open questions

1. **Timestamp granularity:** is a fractional minute like `2.5` enough (default, decimal minutes
   with decimal pad), or should `mm:ss` entry also be accepted? The plan stores minutes as `Double`
   and accepts decimal minutes only; `mm:ss` parsing would be a small addition to `TalkTimestamp`.
2. **Unfocused timestamps:** default shows chips on all timestamped lines (dimmed). Should they only
   appear for the focused line as literally specified? Easy to flip in `GutterOverlay` filtering.
3. **Presenter controls:** default top bar shows elapsed time and Done only. Add Pause/Resume (frozen
   clock + frozen scroll) and/or Restart? Pause would also stop time during manual rebasing.
4. **Markdown rendering:** line-based subset renderer without dependencies (default) vs adding
   `swift-markdown` for full CommonMark in presenter mode.
5. **Delete UX:** confirmation dialog immediately (default) vs a Recently Deleted folder later.
6. **Persistence:** JSON files (default) vs SwiftData. If iCloud sync is planned soon, SwiftData /
   CloudKit is worth choosing before M1.
7. **Timestamp ordering:** default normalises out-of-order or duplicate timestamps silently in
   presenter mode. Prefer flagging them in the editor instead?
