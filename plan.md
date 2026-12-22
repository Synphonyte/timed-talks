# TimedTalks — Implementation Plan

TimedTalks is a Markdown notes app for iPhone, iPad and Mac. Notes are edited like in the iOS Notes
app, each line can carry an optional timestamp in whole minutes, and a presenter mode auto-scrolls a
note so that timestamped lines reach the upper third of the screen at their scheduled time. Presenter
mode exists on iPhone and iPad only; the Mac app is for writing and timing talks, which reach the
presenting device through iCloud.

## Goals

- Note management like iOS Notes: list of notes, create, edit, delete, autosave, on iPhone, iPad and
  Mac.
- Note bodies are plain Markdown.
- A timestamp in whole minutes can be attached to any line from a gutter next to the line.
- On iPhone and iPad, presenter mode scrolls a note in sync with elapsed time, interpolated smoothly
  between timestamped lines, and adapts to manual scrolling without persisting those corrections.
- Notes sync between the user's devices through iCloud.
- SwiftUI, iOS 27+, macOS 27+ (native, no Catalyst), Swift 6, Swift Testing. The app stays in the
  existing `TimedTalks/` and `TimedTalksTests/` folders, which the Xcode project picks up
  automatically.

## Out of scope for the first version

Presenter mode on the Mac, search, folders/tags, sharing/collaboration, attachments, handwriting,
rich-text formatting toolbar, Markdown file export/import, Recently Deleted, watchOS/visionOS.

## Key decisions

| Area | Decision | Why |
| --- | --- | --- |
| Editor | Custom editor wrapping the platform text view (`UITextView` on iOS, `NSTextView` on macOS, both with TextKit 2), not SwiftUI `TextEditor` | A gutter aligned to source lines needs line geometry; the focused line needs caret tracking; presenter mode needs direct `contentOffset` control and `UIScrollViewDelegate` hooks that SwiftUI views do not expose. |
| Text system | TextKit 2 (`NSTextLayoutManager`), TextKit 1 only as a fallback for the presenter | Apple's current text system and the default of both text views. It estimates positions of text that is not laid out yet, but the gutter only needs visible lines, and the presenter lays out the whole note first (see Line geometry). |
| Mac version | Native macOS app from the same multiplatform target, without presenter mode | Feels like a real Mac app. Dropping the presenter removes the hardest platform-specific part, so only the text view wrapper and its delegate are written twice; everything else is shared (see Mac specifics). |
| Timestamp unit | Whole minutes only, stored as `Int`; every number the user types means minutes | Keeps entry simple and unambiguous. No decimals and no `mm:ss`. |
| Line identity | Every line has a stable `UUID` and its text and timestamp live in the note model; the text view's string mirrors the model | Timestamps must stay attached to a line while other lines are inserted, split, joined, or deleted. Stable IDs make that precise. |
| Persistence | SwiftData with iCloud sync (private CloudKit database), behind a `NotesRepository` protocol; one record per note, its lines stored as one encoded value | SwiftData brings sync without a custom sync engine. Keeping the lines together avoids half-synced notes and line-order problems. The protocol keeps the editor and tests independent of SwiftData. |
| Presenter scrolling | Reuse the same text view read-only; a `CADisplayLink` drives `contentOffset` | Per-frame control, exact line offsets after laying out the whole note, and easy detection of manual scrolling versus programmatic scrolling. |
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
    var minutes: Int             // >= 0, whole minutes only
    var seconds: TimeInterval { TimeInterval(minutes) * 60 }
}
```

- A document always contains at least one line. `"a\n"` is two lines, so the line list and the
  newline-separated text always have the same count.
- Timestamps are metadata, never embedded in the Markdown text, so the note remains clean Markdown
  and timestamps can be added/removed without touching the text or undo history.

### Persistence and iCloud sync

The app works with the `Note` struct everywhere; SwiftData is used only inside the storage layer:

```swift
@Model
final class NoteRecord {
    var id: UUID = UUID()
    var createdAt: Date = Date.now
    var modifiedAt: Date = Date.now
    var linesData: Data = Data()   // JSON, see below
}
```

`linesData` holds the lines with their timestamps:

```json
{
  "schemaVersion": 1,
  "lines": [
    { "id": "…", "text": "# Intro", "timestamp": null },
    { "id": "…", "text": "Say hello", "timestamp": 1 }
  ]
}
```

- `TalkTimestamp` encodes as a bare integer (custom single-value `Codable`; the synthesized one would
  write `{"minutes": 1}`). A missing or `null` timestamp means none.
- `schemaVersion` belongs to the storage format, not to `Note`. It allows migrations later, and
  devices with different app versions can sync the same note.
- A note whose lines cannot be decoded (damaged, or written by a newer app version) is logged, shown
  as unreadable and never overwritten; all other notes still load.
- CloudKit rules for the schema: no unique constraints, a default value for every property, optional
  relationships only (none are needed). After the schema is promoted to production it can only be
  added to, never changed, so it is reviewed before the first release.
- Uniqueness of `id` is therefore ensured in code: `save(_:)` looks the record up by `id` and updates
  it, or inserts a new one.
- `NotesRepository` (`loadAll()`, `save(_:)`, `delete(id:)`, and a stream of external changes) is
  implemented by `SwiftDataNotesRepository`, a `@ModelActor`. Tests inject an in-memory container
  with sync turned off (`cloudKitDatabase: .none`).
- External changes are noticed with SwiftData's `HistoryObserver`. It also reports the app's own
  saves, so after each event the notes are reloaded and compared, and only real differences are
  passed on.
- `NotesStore` issues writes strictly in order, so an older version never overwrites a newer one.
  Deleting a note cancels its pending save, so a debounced write cannot bring it back.

Sync behaviour:

- Without an iCloud account or network the app works normally on local data and syncs later.
- Changes from other devices update the list. The open note is updated too, unless it has unsaved
  local edits, in which case the local version is saved and wins. The caret stays on its line (by
  line ID) and the undo history of that note is cleared.
- If the same note was edited on two devices while offline, one version wins as a whole; edits are
  not merged.
- If the open note is deleted on another device, the editor closes as after a local delete. A running
  presenter is not affected by any sync change, since it works on a snapshot.

## Architecture and file layout

```
TimedTalks/
  App/
    TimedTalksApp.swift
    AppCommands.swift             menu commands and keyboard shortcuts
    RootView.swift                NavigationSplitView (iPhone: stack, iPad/Mac: sidebar + detail)
  Models/
    Note.swift                    Note, NoteLine, title/preview/markdown derivation
    TalkTimestamp.swift           whole-minutes value, formatting, parsing, validation
    TimestampConflicts.swift      pure check which timestamps are out of order or duplicate
  Storage/
    NotesRepository.swift
    NoteRecord.swift              SwiftData model and conversion to/from Note
    SwiftDataNotesRepository.swift
    NotesStore.swift              @MainActor @Observable: notes list, selection, debounced saves
  NotesList/
    NotesListView.swift
    NoteRowView.swift
  Editor/
    NoteEditorScreen.swift        SwiftUI host: toolbar, editor, gutter overlay, timestamp popover
    NoteEditorModel.swift         working copy of a note, timestamp edits, line reconciliation
    LineIdentityReconciler.swift  pure text-change -> line ID/timestamp remapping
    EditorCoordinator.swift       shared: edits to model, caret line, geometry reporting
    MarkdownTextView+iOS.swift    UITextView wrapper and delegate (editing and presenting)
    MarkdownTextView+macOS.swift  NSTextView in NSScrollView, wrapper and delegate (editing)
    LineGeometry.swift            line ranges <-> content-space rects, focused line, target offsets
    GutterOverlay.swift           SwiftUI chips and add button positioned from reported geometry
    TimestampPopover.swift        add/edit/remove minutes
    MarkdownStyler.swift          line-based Markdown styling for editor and presenter
  Presenter/                      screen and controller are compiled for iOS only
    PresenterScreen.swift         full-screen view + top bar (elapsed time, Start/Pause, text size, Done)
    PresenterController.swift     clock, display link, scroll delegation, lifecycle
    PresentationTimeline.swift    pure schedule math (anchors, PCHIP, evaluation, inversion, rebase)
    PresenterSession.swift        snapshot of note + in-memory shifted timestamps
TimedTalksTests/
  LineGeometryTests.swift
  LineIdentityReconcilerTests.swift
  MarkdownStylerTests.swift
  NotesRepositoryTests.swift
  NotesStoreTests.swift
  PresentationTimelineTests.swift
  PresenterSessionTests.swift
  TalkTimestampTests.swift
  TimestampConflictsTests.swift
```

State flow: `NotesStore` owns the loaded notes and is the source of truth. `NoteEditorModel` edits
the selected note in the store in memory on every change; saves are debounced (~0.4 s) and flushed on
note switch, view disappearance and `scenePhase` changes (inside a background task, so the write
finishes when the app is backgrounded), and on the Mac also before the app quits. Timestamp
add/edit/remove are immediate edits in the model and go through the same save path. Presenter mode
receives an immutable snapshot plus its own copy of the timestamps and never writes back.

The first version supports a single window (`UIApplicationSupportsMultipleScenes` = `NO` on iPad, a
single `Window` scene on the Mac). Two iPad or Mac windows editing the same note would otherwise
overwrite each other.

## Feature specifications

### Note list and navigation (iOS Notes as reference)

- Root `NavigationSplitView`: sidebar list on iPad and Mac, collapsed stack on iPhone. Selecting a
  note shows the editor; creating a note selects it and focuses the editor.
- List ordered by `modifiedAt` descending. Row shows title, a muted preview snippet, and the modified
  date. Empty state when there are no notes.
- "New note" button in the toolbar creates a blank note. An untouched blank note (no text, no
  timestamps) is discarded when leaving it, like iOS Notes does for a new empty note.
- Delete via swipe action / context menu / Delete key in the list, guarded by a confirmation dialog.
  Deleting the selected note returns to the list (iPhone) or an empty detail placeholder (iPad, Mac).
- Search and folders are intentionally not part of the first version.

### Editor and line identity

The editor edits the note's Markdown source in the platform text view inside the SwiftUI screen. The
rules below apply to both platforms; `UITextView` names stand for their `NSTextView` counterparts.

- The model's `lines` and the text view's string stay in sync. Normal typing flows view → coordinator
  → reconciler → model; `updateUIView`/`updateNSView` must never reassign the text while typing (only
  when the selected note changes or a synced version of it is adopted). Text styling is applied
  through `textStorage` attributes without changing characters.
- Line-level edits are reconciled in `LineIdentityReconciler` from the exact replaced range and
  replacement text:
  - Principle: ID and timestamp follow the text that survives the edit.
  - Typing inside a line keeps the line's ID and timestamp.
  - Pressing Return splits a line; the first resulting line keeps the old ID and timestamp, the new
    line gets a new ID and no timestamp. Exception: Return at the very start of a non-empty line
    inserts a blank line above, so the blank line is the new one and the text keeps its ID and
    timestamp.
  - Joining lines and deleting or replacing a range across lines follow one rule. Lines whose text is
    removed completely are dropped with their timestamps. If text of both the first and the last line
    survives in one resulting line, it keeps the first line's ID and the first line's timestamp,
    otherwise the last line's. If only one of them survives, that line's ID and timestamp are kept.
    If they end up in separate resulting lines, each keeps its own. Everything in between is new.
  - A line that was already blank does not count as removed text: joining it with a line that has no
    timestamp hands its timestamp over.
  - If no text survives, the first resulting line keeps the first line's ID and timestamp.
  - Dropped timestamps are cached by text and neighbour in a small "recently removed" list, so an
    undo that restores a deleted line restores its timestamp. Cutting whole lines and pasting them
    elsewhere in the same note restores them from the same list; copying does not duplicate them.
  - Any text change not described by an edit (undo/redo, programmatic changes) goes through a diff
    reconciliation that pairs old and new lines in order and applies the same rules best-effort.
- `MarkdownStyler` styles the source while editing: headings, emphasis, inline code, fenced code
  blocks, list markers, block quotes and rules get typographic styling; syntax markers remain visible
  but muted. Styling starts at the changed line and continues downwards only until a line's block
  state (inside/outside a code fence) is the same as before. Normal typing restyles one line; typing
  or removing a fence restyles everything it affects.
- The editor scrolls the caret into view as usual (keyboard avoidance via the standard text view
  behaviour inside SwiftUI's safe area).

### Line geometry (TextKit 2)

- Each source line is one paragraph and so one `NSTextLayoutFragment`; its first line fragment is the
  first visual row the presenter needs.
- Editor: the text view subclasses override the viewport layout callbacks that `UITextView` and
  `NSTextView` offer since iOS 27 / macOS 27 (always calling `super`):
  `textViewportLayoutControllerWillLayout` clears the list,
  `textViewportLayoutController(_:configureRenderingSurfaceFor:)` collects the frame of each laid-out
  line, and `textViewportLayoutControllerDidLayout` reports them. Only visible lines are involved,
  and their positions are exact.
- Presenter: before the first frame, and again after every change of width or text size, the whole
  note is laid out (`ensureLayout(for: documentRange)`) and all line positions are read once from top
  to bottom. Content height comes from the last fragment, not from an estimate. The text is read-only
  and talk notes are short, so this is affordable. Anchors are never computed from estimated
  positions.
- Reading positions backwards from the end, or far from the visible area after an edit, is avoided:
  wrong fragment positions were [reported](https://developer.apple.com/forums/thread/756317) there.
- Nothing may access the text view's `layoutManager` property, because that silently switches the
  view to TextKit 1.
- All position queries go through `LineGeometry`. If M0 shows that positions are not exact, the
  presenter's text view is created with `usingTextLayoutManager: false` (TextKit 1) and only
  `LineGeometry` gets a second implementation; the editor stays on TextKit 2.

### Gutter and timestamps

- Left gutter (48 pt; text starts at 56 pt so it never runs under it). On iOS this is the left text
  container inset; `NSTextView` only has a symmetric inset, so the Mac version shifts the text
  container origin and width instead. A SwiftUI overlay draws gutter items from geometry the
  coordinator reports: for each visible source line its rect in the scroll view's coordinate space,
  updated by the viewport layout callbacks (see Line geometry) and on selection change.
- Focused line = the line containing the caret's active end (`textViewDidChangeSelection`); if the
  selection spans lines, the line of the end of the selection. The add button is shown while the text
  view is first responder. Opening the popover moves first responder to its field, so the focused
  line is remembered until the popover closes and focus then returns to the text view. Timestamp
  chips can always be tapped, also when the keyboard is closed.
- Gutter content:
  - Focused line, no timestamp: add button (clock/plus icon, ≥ 44×44 pt hit area).
  - Focused line, has timestamp: timestamp chip showing e.g. `5 min`, tap opens the popover.
  - Non-focused timestamped lines: their timestamp chip in a secondary style (tap focuses that line
    and opens the popover). *Default choice so the speaker can see the timing while writing; see open
    questions.*
  - Conflicting timestamps (see below): red chip with a warning icon, on any line, focused or not.
    The icon and the accessibility label make the conflict recognisable without colour.
- The popover, anchored to the chip or add button (`.presentationCompactAdaptation(.popover)` so it
  stays a popover on iPhone; falls back to a small sheet if the keyboard makes a popover impractical
  on small screens):
  - Minutes text field with a number pad (hardware keyboards: anything but digits is rejected; Return
    saves, Esc cancels), whole minutes only; an existing value is selected for direct typing. When
    adding, the field starts empty: prefilling the previous line's value would create a duplicate if
    saved unchanged.
  - ±1 minute steppers next to the field, never below 0. From an empty field they start at the
    nearest timestamp above, otherwise at 0.
  - Save/Add button disabled while the value is not a whole number ≥ 0; inline validation message.
  - "Remove timestamp" destructive button when editing an existing timestamp.
  - Accessibility labels with the line number and value; chips remain reachable with Dynamic Type
    (cap the gutter font scaling).
- Timestamp display/parsing lives in `TalkTimestamp` with unit tests: whole numbers only (including
  the locale's digits), rejects negative, decimal, `mm:ss`, out-of-range and empty input.
- Timestamps must strictly increase down the note. Conflicts never block typing or saving, but they
  block presenting until they are corrected (see Presenter mode). The largest set of timestamps that
  strictly increases in document order counts as correct (earlier lines win ties), and every other
  timestamp is a conflict and shown in red. So one typo (`1` instead of `5`) marks only that line,
  and of two lines with the same minute the lower one is marked. The popover says what is wrong, e.g.
  "Not later than line 12 (4 min)". Conflicts are computed by `TimestampConflicts`, never stored, and
  update immediately when a timestamp or the line order changes.

### Presenter mode (iPhone and iPad)

Entered from a Present button in the editor toolbar. Full-screen view with a slim top bar (elapsed
time `mm:ss`, Start/Pause, text size, Done) and the note rendered read-only in the shared text view;
no gutter, no keyboard, no editing. Entering takes a snapshot: original line timestamps plus a
session copy that presenter mode may adjust.

The presenter does not open while the note has any conflicting timestamp. Tapping Present then shows
an alert with the number of conflicts, e.g. "2 timestamps need correcting", and a "Show" button that
scrolls to the first one and focuses its line. The Present button stays tappable rather than
disabled, so the reason is always visible.

#### Controls

- The presenter opens ready but stopped at `0:00`; the clock starts when the speaker taps Start, so
  it can be opened before the talk begins.
- Pause freezes clock and scrolling; Resume continues from there. Scrolling while paused rebases
  against the frozen time. Leaving and re-entering restarts.
- Text size can be made larger or smaller at any time. The size is an app-wide setting, separate from
  the editor's text size.
- The screen must not lock during a talk: `UIApplication.shared.isIdleTimerDisabled` is `true` while
  the presenter is visible and reset when it closes.

#### Rendering

- The presenter shows rendered Markdown rather than source: headings larger/bold, emphasis with
  fonts, inline code and fenced blocks monospaced, list and quote markers styled/indented. Markup
  characters are hidden, but the line count stays 1:1 with the source lines so line indices, geometry
  and timestamps map directly.
- Supported subset (line renderer): ATX headings, emphasis/strong/strikethrough, inline code, fenced
  code blocks, unordered/ordered list items, block quotes, thematic breaks. Full CommonMark is not a
  goal; switching to `swift-markdown` later only touches `MarkdownStyler`.

#### Schedule math (`PresentationTimeline`, pure and unit-tested)

Let $H$ be the viewport height and $C$ the height of the text (all in points; insets accounted for).
Empty space of $\tfrac{2}{3}H$ is added below the text so that even the last line can reach the upper
third. The maximum content offset is therefore $M = \max(0, C - \tfrac{H}{3})$. For a timestamped
line $\ell$ let $y_\ell$ be the content-space top and $r_\ell$ the height of its *first visual row*.
A source line can be a long wrapped paragraph, and its beginning is what must be readable at the
scheduled time. The anchor offset places the center of that row one third down the screen:

$$p_\ell = \operatorname{clamp}\!\left(y_\ell + \tfrac{r_\ell}{2} - \tfrac{H}{3},\; 0,\; M\right)$$

Only lines in the top third of the note are affected by the clamp; they are already visible at the
start and stay at or above the one-third mark.

Anchors are $(t_k, p_k)$ with $t_k = 60 \cdot \text{minutes}_\ell$ in document order. The presenter
only opens without conflicts, so times strictly increase and positions never decrease; building a
timeline from conflicting timestamps fails instead of guessing an order. An implicit start anchor
$(0, 0)$ represents the top of the note, unless a line has an explicit timestamp of 0, which then
defines the start position.

The base curve $Y_{\text{base}}(t)$ is monotone cubic Hermite (PCHIP) interpolation through the
anchors, constant before the first and after the last anchor. The slope at the first and last anchor
is set to 0, so scrolling eases in and out. The curve hits every anchor exactly, has continuous
velocity, and never overshoots. `offset(at:)` and `invert(offset:near:)` are pure functions. Where
the curve is flat, many times share one offset; `invert` then returns the time closest to `near`;
presenter sessions evaluate the base curve with a cumulative time shift as described below.

#### Driving the scroll

- Presenter starts at `offset(at: 0)` with elapsed time 0. A `CADisplayLink` on the main run loop in
  `.common` mode evaluates `offset(at: elapsed)` each frame and sets `contentOffset` directly
  (`animated: false`). The clock is injectable so tests can drive time deterministically.
- Elapsed time uses a monotonic clock (`ContinuousClock`), starts with the Start button and excludes
  paused time.

#### Manual scrolling

The user may scroll at any time; the display link stops writing offsets while the user interacts, the
clock keeps running, and the system's deceleration runs untouched. An interaction is detected in two
ways:

- Touch and trackpad: `isTracking`, `isDragging` or `isDecelerating` is true. This also covers a
  finger that only rests on the screen without dragging.
- Mouse wheel, scroll bar and keyboard scrolling with accessories on iPad, which may not set those
  flags: `scrollViewDidScroll` reports an offset that the display link did not write. Offset changes
  caused by relayout (see below) do not count. It ends once the offset has not changed for 0.2 s.

The display link checks each frame whether the interaction is over. The session then rebases by
adjusting its in-memory timestamps:

- The session keeps the note's anchors and a single cumulative time shift $\delta$ (initially 0).
  A line's effective timestamp is $t_k + \delta$, so the presented offset at elapsed time $e$ is
  $Y_{\text{base}}(e - \delta)$: shifting all timestamps by the same amount translates the base curve
  in time without changing its shape.
- At rest, capture the offset $y^*$ and elapsed time $t^*$. If $y^*$ lies in the curve's position
  range, find $s$ with $Y_{\text{base}}(s) = y^*$ by inversion, choosing the $s$ closest to the
  current schedule time $t^* - \delta$, and set $\delta = t^* - s$. The position the user left is now
  exactly where the schedule is at "now", and every upcoming timestamped line keeps its interval
  relative to that position: scrolling ahead moves upcoming timestamps earlier, scrolling back pushes
  them later. This works in both directions, including back to the top.
- Choosing the closest $s$ matters where the curve is flat, typically at the top: a small nudge that
  ends at the same offset leaves the schedule unchanged instead of restarting the flat section.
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
- Rotation, window or Split View resizing on iPad, Dynamic Type or presenter text size changes rewrap
  the text, so an old offset no longer means the same line. They recompute the anchors and rebuild
  the curve but keep $\delta$; the view then shows `offset(at:)` for the unchanged schedule time.
  They never rebase. If the view is held below the last anchor, the topmost visible line is kept in
  place instead.
- Notes without any timestamps can still be presented; the view simply stays at the top with no
  autoscroll.
- Exiting presenter returns to the editor with the note unchanged.

### Mac specifics

- One multiplatform target with native macOS as a destination, macOS 27+, and the same bundle ID, so
  all devices use the same iCloud container. Mac Catalyst and "Designed for iPad" on the Mac are
  turned off, otherwise the iPad version with presenter mode would also be offered there.
- The Mac app needs the App Sandbox with outgoing network access and, for sync, the iCloud and push
  notification entitlements.
- Shared with iOS: models, storage and sync, notes list, line reconciliation, conflict check,
  Markdown styling (fonts and colours through small platform aliases), line geometry
  (`NSTextLayoutManager` exists on both), gutter overlay and popover.
- Written for the Mac: the `NSTextView` wrapper and its delegate. Automatic quote, dash and text
  replacements arrive as ordinary edits and go through the reconciler.
- There is no Present button. Conflicting timestamps are still shown in red, so a talk is ready when
  it reaches the iPhone or iPad.
- Menu commands with shortcuts: New Note (⌘N) and Add/Edit Timestamp (⌘T). They also work with a
  hardware keyboard on iPad.

## Milestones

### M0 — Presenter spike

- Raise the deployment target in the Xcode project and the README from iOS 18 to iOS 27.
- Throwaway-quality presenter with a hard-coded note and timestamps: TextKit 2 text view, anchors,
  curve, display link, manual scroll and rebase. No storage or editor.
- Check on a real iPhone and iPad: smoothness at slow reading speed, exact line positions, rotation
  and window resizing, a manual scroll during playback by touch, trackpad and mouse wheel.
- Check TextKit 2 with a long note and mixed fonts: every line's position computed up front matches
  its position once it is on screen (within 1 pt), content height and offset do not jump while
  scrolling, both also after rotation and text size changes. Include the first line and a blank last
  line.

**Done when:** the scrolling feels right on both devices and line positions are exact, or the
presenter has been switched to the TextKit 1 fallback. This is the riskiest part of the app, so it
comes before anything is built on top of it.

### M1 — Notes core

- `Note`/`NoteLine`/`TalkTimestamp` models, `NoteRecord`, `SwiftDataNotesRepository`, `NotesStore`
  with debounced, ordered saves. The schema follows the CloudKit rules from the start; sync itself
  stays off until M5. Add the native Mac destination (macOS 27) and turn off multiple windows in the
  project.
- `RootView` with `NavigationSplitView`, `NotesListView`, row view, empty state, create/delete/
  confirmation, empty-note discard, basic plain-text editor (`TextEditor` acceptable for this step).
- Unit tests: repository round-trip/delete/unreadable note, store ordering and flush, delete with a
  pending save, title/preview derivation.

**Done when:** notes can be created, edited, deleted and survive relaunch on iPhone, iPad and Mac.

### M2 — Custom Markdown editor

- Replace `TextEditor` with `MarkdownTextView` + `EditorCoordinator` + `LineGeometry`, first on iOS,
  then the `NSTextView` version for the Mac.
- Implement `MarkdownStyler` for the editor subset and wire styling to changed lines.
- Implement `LineIdentityReconciler` with all edit/join/split/undo/cut-paste rules and tests.
- Guardrails: never reset text while editing, styling does not touch characters or undo history.

**Done when:** editing feels the same as M1, line IDs are tracked correctly across edits, styling
renders, and reconciler tests pass, on iPhone, iPad and Mac.

### M3 — Gutter and timestamps

- `NoteEditorModel` timestamp operations, `TimestampConflicts` with tests, `GutterOverlay` positioned
  from coordinator geometry, focused-line tracking, add button, chips, red conflict chips,
  `TimestampPopover` add/edit/remove with validation.
- Persistence of timestamps through the normal save path, `TalkTimestamp` parsing/formatting tests,
  accessibility labels.

**Done when:** timestamps can be added, edited and removed on any line, stay attached through edits
and relaunch, and only the focused line offers the add button. Unit tests pass.

### M4 — Presenter mode

- `PresentationTimeline` (anchors, PCHIP, `offset(at:)`, `invert(offset:near:)`, rebase) with tests
  covering anchors, uniform spacing, irregular spacing, clamping, rejected conflicts, flat sections,
  geometry changes, rebase forward/backward/past end and preservation of gaps.
- `PresenterSession` with session-only timestamp shifts; test that exiting leaves the note unchanged.
- `PresenterController`: injectable clock, display link loop, manual-scroll detection and rebase,
  `scrollsToTop` suppression, geometry-change handling, keeping the display awake.
- `PresenterScreen` with rendered Markdown, elapsed clock, Start/Pause, text size and Done button;
  Present button in editor toolbar with the conflict check and alert; presenter rendering shares
  `MarkdownStyler`.

**Done when:** presenter mode places the first row of each timestamped line one third down the screen
at its time (lines in the top third of the note may sit higher), including the last line, with smooth
interpolation, manual scrolling ahead/behind adjusts upcoming timing smoothly, status bar taps do not
scroll to top, a note with conflicts cannot be presented, and exit restores the original
note/timestamps.

### M5 — iCloud sync

- Add the iCloud (CloudKit) and Background Modes (remote notifications) capabilities and a container;
  this needs admin access to the Apple Developer account. Turn sync on in the model configuration.
- Initialise the CloudKit development schema, review it, and promote it to production before the
  first TestFlight or App Store build.
- Handle external changes in `NotesStore` and the open editor as described under sync behaviour.

**Done when:** creating, editing and deleting notes, including timestamps, on one device shows up on
another; offline edits sync later; typing is never interrupted by an incoming change.

### M6 — Polish and QA

- Mac pass: menu commands and shortcuts, gutter and popover sizes, sandboxed build.
- iPad layout refinements, keyboard/caret visibility, dynamic type, accessibility audit of gutter and
  popover, long-note performance check, unreadable-note handling surfaced in UI, README usage notes.
- Manual QA checklist run on iPhone, iPad and Mac.

## Testing and QA

Automated (`TimedTalksTests`, Swift Testing; run via `xcodebuild test -scheme TimedTalks -destination
'platform=iOS Simulator,name=<simulator name>'`, and for the Mac with `-destination
'platform=macOS'`):

- `TalkTimestampTests`: formatting, whole-number parsing, validation, comparison, encoding as an
  integer.
- `LineGeometryTests`: a real text view with wrapped lines and mixed fonts reports correct row
  positions, also far below the visible area.
- `LineIdentityReconcilerTests`: typing, split, Return at line start, join, multi-line
  replace/paste/delete, cut and paste, undo restore.
- `NotesStoreTests`: create/delete/order, debounce and flush, ordered writes, delete with a pending
  save, reload after restart, external changes with and without unsaved local edits, remote delete.
- `MarkdownStylerTests`: editor styling keeps source characters, code fence changes restyle following
  lines; presenter rendering hides markers, keeps line count, styles blocks.
- `TimestampConflictsTests`: single typo too low or too high, duplicate, first line wins, no
  conflicts.
- `PresentationTimelineTests`: exact anchor hits, monotone PCHIP values, last line reaches one third,
  start/end hold, rejected conflicts, inversion round-trips and flat sections, rebase cases (forward,
  backward, to top, past end), geometry change keeps the schedule time, and gap preservation.
- `NotesRepositoryTests`: round trip, update instead of duplicate, delete, unreadable note is kept.
- `PresenterSessionTests`: a note with conflicts is refused; timestamp shifts are session-only; note
  snapshot unchanged after exit.

Manual QA checklist (iPhone, iPad and Mac):

- Create, edit, switch, delete notes; autosave survives app relaunch and backgrounding.
- Gutter add button appears only on the focused line and moves with the caret; popover add/edit/
  remove; invalid input rejected; conflicts shown in red; keyboard does not hide the field.
- Timestamps stay on the right lines when inserting above, splitting, joining, pasting and deleting.
- Sync between iPhone, iPad and Mac (real devices): create, edit, delete, offline edits, incoming
  change while the note is open.
- Present is refused with an alert while conflicts exist and works once they are corrected.
- Presenter (iPhone and iPad): Start/Pause, text size, screen stays awake, smooth motion between
  lines, correct arrival in the upper third, rotation keeps the schedule, manual scroll forward/back
  then resume, top status-bar tap does not jump to top, Done exits without changing timestamps,
  re-entering starts from original values.
- Mac: menu shortcuts, no Present button, gutter follows scrolling and window resizing, a talk
  written on the Mac can be presented on iPhone and iPad after syncing.

## Open questions

1. **Unfocused timestamps:** default shows chips on all timestamped lines (dimmed). Should they only
   appear for the focused line as literally specified? Easy to flip in `GutterOverlay` filtering.
2. **Text after the last timestamp:** default holds at the last timestamped line, so longer text
   below it needs manual scrolling. Hint in the editor to add a timestamp near the end instead?
3. **Markdown rendering:** line-based subset renderer without dependencies (default) vs adding
   `swift-markdown` for full CommonMark in presenter mode.
4. **Delete UX:** confirmation dialog immediately (default) vs a Recently Deleted folder later.
