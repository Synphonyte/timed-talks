# TimedTalks — Implementation Plan

TimedTalks is a Markdown notes app for iPhone, iPad and Mac. Notes are edited like in the iOS Notes
app, each line can carry an optional timestamp in whole minutes, and a presenter mode follows the
talk: the text stands still while it is being read and scrolls on in short steps, timed by the
timestamps. Presenter mode exists on iPhone and iPad only; the Mac app is for writing and timing
talks, which reach the presenting device through iCloud.

## Goals

- Note management like iOS Notes: list of notes, create, edit, delete, autosave, on iPhone, iPad and
  Mac.
- Note bodies are plain Markdown.
- A timestamp in whole minutes can be attached to any line from a gutter next to the line.
- On iPhone and iPad, presenter mode estimates from the timestamps which row is being spoken, keeps
  the text still while that row is in the reading zone, and otherwise scrolls it smoothly to the
  upper third. It adapts to manual scrolling without persisting those corrections.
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
| Presenter scrolling | The text stands still and moves in steps: when the estimated current row reaches the lower third, it is scrolled to the upper third in 1.2 s | Text in constant slow motion is hard to read. |
| Presenter mechanics | A read-only text view of the same kind, without the gutter and focus handling of the editor; a `CADisplayLink` drives `contentOffset` during a step | Exact row offsets after laying out the whole note, full control over a step (it can be interrupted at any moment), and easy detection of manual scrolling versus programmatic scrolling. |
| Current row marker | None | Decided by the user: the estimated current row is not marked on the screen. |
| Current row estimate | Linear interpolation between timestamped lines | The estimate is never shown directly, so a smooth curve would add complexity without a visible benefit. Linear is simple, never runs backwards, and every position belongs to exactly one time (one exception: a wait on the first row, see Schedule math). |
| Manual scroll in presenter | Rebase the schedule by shifting the session's timestamps in memory by as much as the text was moved | The place the user leaves becomes "now", and the gaps to upcoming timestamps are preserved. Small scrolls have small effects. The note itself is never modified. |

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
  and timestamps can be added/removed without touching the text. These changes can be undone (see
  Gutter and timestamps).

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
- External changes are noticed with SwiftData's `HistoryObserver`. The repository's context sets a
  transaction author, and transactions with that author are the app's own saves and are skipped.
  For every other transaction only the notes it names are reloaded and passed on.
  `HistoryObserver` can only select authors, not exclude them, and it only counts events
  (`eventCounter`, which also rises for the app's own saves and for the sync's bookkeeping). So each
  event is only a prompt to read the history after the last known token. `NoteRecord.id` is
  preserved on deletion, because the history otherwise does not say which note was deleted.
- A new blank note exists only in memory. It is saved with its first text or timestamp, so an empty
  note never shows up on other devices and disappears again.
- `NotesStore` issues writes strictly in order, so an older version never overwrites a newer one.
  Deleting a note cancels its pending save, so a debounced write cannot bring it back.

Sync behaviour:

- Without an iCloud account or network the app works normally on local data and syncs later.
- Changes from other devices update the list. The open note is updated too, unless it has unsaved
  local edits, in which case the local version is saved and wins. The caret stays on its line (by
  line ID; if that line was deleted, it moves to the end of the nearest remaining line above, or to
  the start of the note) and the undo history of that note is cleared.
- If the same note was edited on two devices while offline, one version wins as a whole; edits are
  not merged.
- If the open note is deleted on another device, the editor closes as after a local delete. A running
  presenter is not affected by any sync change, since it works on a snapshot.
- The note list shows a small sync status, so that it is visible whether a talk written on the Mac
  has arrived before presenting: "Syncing…" while an import or export is running, "Updated" with
  the time of the last finished import, and "Not syncing" with the reason after an error or without
  an iCloud account. It comes from `NSPersistentCloudKitContainer.eventChangedNotification`, which
  the container underneath SwiftData posts. Opening the presenter never waits for a sync.
- Apple [confirms](https://developer.apple.com/forums/thread/763876) that this notification works with
  SwiftData, but only in the developer forum, so the sync smoke test (see M1) must show it arriving. If
  it does not, the status is derived without it: "Updated" with the time of the last change from
  another device that `HistoryObserver` led to, and "Not syncing" without an iCloud account
  (`CKContainer.accountStatus()`). "Syncing…" and errors of single transfers are then not shown.

## Architecture and file layout

```
TimedTalks/
  App/
    TimedTalksApp.swift
    AppLifecycle.swift            saves before the app is suspended (iOS) or quits (Mac)
    AppCommands.swift             menu commands and keyboard shortcuts
    RootView.swift                NavigationSplitView (iPhone: stack, iPad/Mac: sidebar + detail)
  Models/
    Note.swift                    Note, NoteLine, title/preview/markdown derivation
    MarkdownText.swift            splitting into lines, plain text of a line for titles (uses MarkdownLine)
    TalkTimestamp.swift           whole-minutes value, formatting, parsing, validation
    TimestampConflicts.swift      pure check which timestamps are out of order or duplicate
  Storage/
    NotesRepository.swift
    StoredLines.swift             JSON format of a note's lines
    NoteRecord.swift              SwiftData model and conversion to/from Note
    SwiftDataNotesRepository.swift
    NotesStore.swift              @MainActor @Observable: notes list, selection, debounced saves
  NotesList/
    NotesListView.swift
    NoteRowView.swift
  Editor/
    NoteEditorScreen.swift        SwiftUI host: toolbar, editor, timestamp popover
    NoteEditorModel.swift         working copy of a note, timestamp edits, line reconciliation
    TextEdit.swift                pure description of one edit, line break normalisation
    LineIdentityReconciler.swift  pure text-change -> line ID/timestamp remapping
    EditorCoordinator.swift       shared: edits to model, caret line, geometry reporting
    MarkdownTextView+iOS.swift    UITextView wrapper and delegate (editing)
    MarkdownTextView+macOS.swift  NSTextView in NSScrollView, wrapper and delegate (editing)
    LineGeometry.swift            reads the positions of the visual rows from TextKit
    RowLayout.swift               pure: visual rows of a text, search, conversion between layouts
    GutterItem.swift              pure: which lines have a gutter item, and how much space it gets
    GutterView.swift              SwiftUI chips and add button, hosted inside the scrolling content
    TimestampDraft.swift          pure: what is typed in the popover, steps, messages
    TimestampPopover.swift        add/edit/remove minutes
    MarkdownSyntax.swift          pure parser: block, inline styles, prefixes and code fence of one line
    MarkdownStyler.swift          line-based Markdown styling
    EditorStyle.swift             fonts (also used by the presenter) and colours
  Presenter/                      screen and controller inside #if os(iOS)
    PresenterScreen.swift         full-screen view + top bar (elapsed time, shift, Start/Pause, text size, Done)
    PresenterController.swift     connects text view, clock, session and stepper; manual scrolling
    PresenterTextView.swift       read-only UITextView that tells when its size changes
    PresenterRenderer.swift       Markdown source -> text without markers, one paragraph per line
    TalkClock.swift               pure: elapsed time without pauses
    DisplayLink.swift             calls back once per frame
    PresentationTimeline.swift    pure schedule math (anchors, current position, inversion, rebase)
    ScrollStepper.swift           pure step logic (reading zone, when to step, target, easing)
    PresenterSession.swift        schedule of one talk: in-memory shift, shift shown in the top bar
TimedTalksTests/
  EditorTextViewTests.swift
  GutterItemTests.swift
  LineGeometryTests.swift
  LineIdentityReconcilerTests.swift
  MarkdownStylerTests.swift
  NotesRepositoryTests.swift
  NotesStoreTests.swift
  NoteTests.swift
  PresentationTimelineTests.swift
  PresenterControllerTests.swift
  PresenterRendererTests.swift
  PresenterSessionTests.swift
  RowLayoutTests.swift
  ScrollStepperTests.swift
  TalkClockTests.swift
  TalkTimestampTests.swift
  TimestampConflictsTests.swift
  TimestampDraftTests.swift
```

`Spike/` holds only the iCloud sync test and its menu, which are removed in M5.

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
- Every change of the text is taken from the text storage delegate (`didProcessEditing`, with the
  edited range and the change in length; attribute-only edits are ignored). It reports all changes,
  also undo and redo, dictation, drag and drop, autocorrection and Writing Tools, for which
  `shouldChangeTextIn` is not called reliably.
- A line ends only at `\n`. Other line and paragraph breaks (`\r\n`, `\r`, U+2028, U+2029, U+0085)
  are replaced by `\n`. Otherwise TextKit would break paragraphs where the model has none, and one
  source line would no longer be one layout fragment.
  - When a note is loaded or adopted from sync, this happens before the text view gets the text.
  - After an edit, one mechanism covers every source, also dictation, Writing Tools and drag and drop.
    The storage delegate only remembers the edited range, since changing characters there would
    invalidate the ranges the undo manager has just recorded. In `textViewDidChange`/`textDidChange`,
    other breaks in that range are replaced from back to front through the text view's own editing
    methods (`replace(_:withText:)`, on the Mac `insertText(_:replacementRange:)`). In `\r\n` only
    the `\r` is removed.
  - The replacement belongs to the same event as the edit, so the undo manager groups both into one
    undo step. The reconciler sees it as an ordinary second edit, and geometry is read only after it.
  - It waits while text is still being composed (`markedTextRange`) or Writing Tools is working
    (`isWritingToolsActive`), and then runs when that ends, as an undo step of its own.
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
  - Text that is replaced by almost the same text also survives: within one edit across several lines
    (Writing Tools, "Replace All"), a line with a timestamp is recognised by its text, or by having
    more than half of its words in common with a new line at the same place.
  - Dropped timestamps are cached by text and neighbour in a small "recently removed" list. Cutting
    whole lines and pasting them elsewhere in the same note restores them from it; copying does not
    duplicate them.
  - Undo and redo lead back to a text that was there before, so the reconciler keeps the line changes
    of the last edits and takes IDs and timestamps from there. One undo may revert several edits,
    since the system groups them; it goes back as many as it takes to get to the same text.
    Changes of a timestamp are steps of their own in the same list, since otherwise undoing an edit
    would also bring back an old timestamp.
  - Only if the reported range does not match the text (a safety net that should not occur) a diff
    reconciliation pairs old and new lines in order and applies the same rules best-effort.
- `MarkdownStyler` styles the source while editing: headings, emphasis, inline code, fenced code
  blocks, list markers, block quotes and rules get typographic styling; syntax markers remain visible
  but muted. Styling starts at the changed line and continues downwards only until a line's block
  state (inside/outside a code fence) is the same as before. Normal typing restyles one line; typing
  or removing a fence restyles everything it affects.
- The editor scrolls the caret into view as usual (keyboard avoidance via the standard text view
  behaviour inside SwiftUI's safe area).

### Line geometry (TextKit 2)

- Each source line is one paragraph and so one `NSTextLayoutFragment`; its line fragments are the
  visual rows the presenter needs.
- Editor: the text view subclasses override the viewport layout callbacks that `UITextView` and
  `NSTextView` offer since iOS 27 / macOS 27 (always calling `super`):
  `textViewportLayoutControllerWillLayout` clears the list,
  `textViewportLayoutController(_:configureRenderingSurfaceFor:)` collects the frame of each laid-out
  line, and `textViewportLayoutControllerDidLayout` reports them. Only visible lines are involved,
  and their positions are exact.
- Fragment frames are in text container coordinates. `LineGeometry` converts them to content space
  in one place by adding the text container inset (on the Mac the text container origin), and
  nothing else does this conversion.
- Presenter: before the first frame, and again after every change of width or text size, the whole
  note is laid out (`ensureLayout(for: documentRange)`) and the positions of all visual rows are read
  once from top to bottom. Content height comes from the last fragment, not from an estimate. The
  text is read-only and talk notes are short, so this is affordable. Anchors are never computed from
  estimated positions. If TextKit reports no row for a line with a timestamp, the presenter does not
  open and names the line; a later layout that has the row solves it. If that happens during a talk, after a rotation or a change of text size,
  the talk continues without that timestamp until the next layout.
- Reading positions backwards from the end, or far from the visible area after an edit, is avoided:
  wrong fragment positions were [reported](https://developer.apple.com/forums/thread/756317) there.
- Nothing may access the text view's `layoutManager` property, because that silently switches the
  view to TextKit 1.
- All position queries go through `LineGeometry`. If positions turn out not to be exact, the
  presenter's text view is created with `usingTextLayoutManager: false` (TextKit 1) and only
  `LineGeometry` gets a second implementation; the editor stays on TextKit 2.

### Gutter and timestamps

- Left gutter (48 pt; text starts at 56 pt so it never runs under it). On iOS this is the left text
  container inset; `NSTextView` only has a symmetric inset, so the Mac version shifts the text
  container origin and width instead. The gutter items are SwiftUI views hosted inside the text
  view's scrolling content, on both platforms, and placed in content coordinates. They therefore move
  with the text by themselves and cannot lag behind while scrolling. The viewport layout callbacks
  (see Line geometry) add and place the items of lines that become visible; text, timestamp and
  selection changes update them.
- Focused line = the line containing the caret's active end (`textViewDidChangeSelection`); if the
  selection spans lines, the line of the end of the selection. The add button is shown while the text
  view is first responder. Opening the popover moves first responder to its field, so the focused
  line is remembered until the popover closes and focus then returns to the text view. Timestamp
  chips can always be tapped, also when the keyboard is closed.
- Gutter content:
  - Focused line, no timestamp: add button (plus icon). Every item can be tapped in an area
    44 pt high; items of lines closer together share the space between them.
  - Focused line, has timestamp: timestamp chip showing e.g. `5 min`, tap opens the popover.
  - Non-focused timestamped lines: their timestamp chip in a secondary style (tap focuses that line
    and opens the popover). *Default choice so the speaker can see the timing while writing; see open
    questions.*
  - Conflicting timestamps (see below): red chip with a warning icon, on any line, focused or not.
    The icon and the accessibility label make the conflict recognisable without colour.
- The popover, anchored to the chip or add button (`.presentationCompactAdaptation(.popover)` so it
  stays a popover on iPhone; a sheet on iPhone in landscape, where the keyboard leaves no room for a
  popover). While it is open, the caret is on its line. Closing it returns to the text, also when the
  keyboard was closed before:
  - Minutes text field with a number pad (hardware keyboards: anything but digits is rejected; Return
    saves, Esc cancels), whole minutes only; an existing value is selected for direct typing. When
    adding, the field starts empty: prefilling the previous line's value would create a duplicate if
    saved unchanged.
  - ±1 minute steppers next to the field, never below 0. From an empty field they start at the
    nearest timestamp above, otherwise at 0, so the first tap on plus gives one minute more than that.
  - Save/Add button disabled while the value is not a whole number from 0 to 999; inline validation
    message. A value that would be a conflict can be saved, but the popover already says so while it
    is typed.
  - "Remove Timestamp" destructive button when editing an existing timestamp.
  - Accessibility labels with the line number and value; chips remain reachable with Dynamic Type
    (cap the gutter font scaling). VoiceOver treats a text view as one element, so the gutter items
    are also offered as its custom actions.
- Timestamp display/parsing lives in `TalkTimestamp` with unit tests: whole numbers only (including
  the locale's digits), rejects negative, decimal, `mm:ss`, out-of-range and empty input.
- Adding, changing and removing a timestamp are registered with the text view's undo manager, in the
  same order as text edits, so an accidental removal can be undone directly. The undo entry refers to
  the line by its ID, which the reconciler restores when later edits are undone.
- Timestamps must strictly increase down the note. Conflicts never block typing or saving, but they
  block presenting until they are corrected (see Presenter mode). The largest set of timestamps that
  strictly increases in document order counts as correct (if several sets are equally large, the one
  with the earliest lines: compare their line numbers in order, the smaller first difference wins),
  and every other timestamp is a conflict and shown in red. So one typo (`1` instead of `5`) marks
  only that line, and of two lines with the same minute the lower one is marked. The popover says
  what is wrong, in the direction that applies: "Not later than line 12 (4 min)" for a value that
  is too low, "Not earlier than line 20 (9 min)" for one that is too high. Conflicts are computed by
  `TimestampConflicts`, never stored, and update immediately when a timestamp or the line order
  changes.

### Presenter mode (iPhone and iPad)

Entered from a Present button in the editor toolbar (disabled for a blank note). It is presented by
`RootView`, so that a talk continues if the editor goes away, for example when the window changes its
size. Full-screen view with a slim top bar (elapsed
time `mm:ss`, schedule shift, Start/Pause, text size, Done) and the note rendered read-only;
no gutter, no keyboard, no editing. Entering takes a snapshot: original line timestamps plus a
session copy that presenter mode may adjust.

The presenter does not open while the note has any conflicting timestamp. Tapping Present then shows
an alert with the number of conflicts, e.g. "2 timestamps need correcting", and a "Show" button that
scrolls to the first one and focuses its line. The Present button stays tappable rather than
disabled, so the reason is always visible.

#### Controls

- The presenter opens ready but stopped at `0:00`; the clock starts when the speaker taps Start, so
  it can be opened before the talk begins.
- Pause freezes the clock, so no new step starts; a step already moving is finished. Resume continues
  from there. Scrolling while paused rebases against the frozen time. Leaving and re-entering
  restarts.
- Text size can be made larger or smaller at any time. The size is an app-wide setting, separate from
  the editor's text size and independent of Dynamic Type: it is chosen for the distance to the device
  while speaking, and the text must not rewrap during a talk because of a system setting.
- The screen must not lock during a talk: `UIApplication.shared.isIdleTimerDisabled` is `true` while
  the presenter is visible and reset when it closes.
- Leaving the app during a talk (a call, Control Centre, another app) does not stop the talk: the
  clock keeps running, also while the display link is suspended. Back in the foreground the idle
  timer is set again and the normal rule applies at once, so if the current row has passed the
  lower third, one step brings it to the upper third. There is no grace period, since nothing was
  scrolled by hand. If the system ended the app meanwhile, the presenter starts over.

#### Schedule shift in the top bar

Manual scrolling shifts the schedule (see Manual scrolling), and the elapsed time alone then no
longer tells the speaker whether the talk is on time. The top bar therefore shows the accumulated
shift $\delta$ next to the elapsed time. Nothing is marked in the text.

- Direction: plus means later than planned, minus means earlier. `+2 min` says that every upcoming
  timestamp is now reached 2 minutes later than written, so the talk ends 2 minutes late; `−2 min`
  says 2 minutes early. Scrolling back or holding the text gives plus, scrolling ahead gives minus.
- Rounding: to the nearest whole minute, halves away from zero (90 s is `+2 min`, 89 s is
  `+1 min`), with the sign always shown.
- No shift: while the rounded value is 0, that is less than 30 s either way, nothing is shown.
- Nothing scheduled: a note without timestamps never shows a shift. While the schedule is inactive
  (the text was scrolled below the last timestamped line or above a line with timestamp 0), a dash
  `–` is shown instead of a number, because no time belongs to that position.
- The value changes only when an interaction ends, not while the text is being scrolled, and never
  by itself. It is in the secondary text colour; red stays reserved for conflicts.
- Accessibility label in words, e.g. "2 minutes later than planned", "Outside the schedule".
- The display is a pure function of the session (`shiftDisplay`: hidden, a signed number of
  minutes, or the dash) and unit-tested.

#### Rendering

- The presenter shows rendered Markdown rather than source: headings larger/bold, emphasis with
  fonts, inline code and fenced blocks monospaced, list and quote markers styled/indented. Markup
  characters are hidden, but the line count stays 1:1 with the source lines so line indices, geometry
  and timestamps map directly.
- List items hang: wrapped rows align with the text behind the bullet or number. Nested items and
  quotes are indented, quotes with everything in them are also in the secondary colour. A code fence becomes a blank row and a
  rule a short dash line. The indentation is limited, so that large text still fits on an iPhone.
- Supported subset (line renderer): ATX headings, emphasis/strong/strikethrough, inline code, fenced
  code blocks, unordered/ordered list items, block quotes, thematic breaks. Full CommonMark is not a
  goal; switching to `swift-markdown` later only touches `PresenterRenderer`.

#### Schedule math (`PresentationTimeline`, pure and unit-tested)

All positions are in points in content space. The timeline answers one question: which row is being
spoken at a given time?

Anchors are $(t_k, y_k)$ with $t_k = 60 \cdot \text{minutes}$ and $y_k$ the center of the *first
visual row* of the timestamped line, in document order. The presenter only opens without conflicts,
so times and positions strictly increase; building a timeline from conflicting timestamps fails
instead of guessing an order. An implicit start anchor at time 0 is the first row of the note, unless
a line has an explicit timestamp of 0, which then is the start.

One exception: if the first line has a timestamp above 0, the implicit start and that timestamp are
two anchors at the same position. The text then waits on the first row until that time, and this
position belongs to a whole span of times. It is the only place where a position has more than one
time.

The current position $R(t)$ is the linear interpolation between the anchors and stays at the last
anchor after the last timestamp. The *current row* is the visual row whose center is closest to
$R(t)$; exactly between two rows it is the upper one, and rows without height are skipped. Rows, not
lines, are used so that the text also moves on within a long wrapped paragraph. `position(at:)` and
`time(at:closestTo:)` (the inverse within the range of the anchors) are pure functions. For the
first row with a wait (see above) the inverse returns the time of that span that is closest to a
reference time given by the caller.

#### Reading zone and steps (`ScrollStepper`, pure and unit-tested)

Let $H$ be the usable viewport height, without top bar and safe areas, and $C$ the height of the text
without the empty space added below it.

- The text stands still as long as the center of the current row is above the lower third of the
  screen, i.e. less than $\tfrac{2}{3}H$ below the top of the viewport.
- As soon as it is at or below that mark, one step starts: the text scrolls until the center $y$ of
  the current row is one third down the screen. The target offset is
  $\operatorname{clamp}(y - \tfrac{H}{3},\; 0,\; M)$ with $M = \max(0, C - \tfrac{H}{3})$. For this,
  empty space of $\tfrac{2}{3}H$ is added below the text, so that even the last row can reach the
  upper third.
- A step takes 1.2 s (decided by the user) with ease-in-out, in real time and independent of the
  schedule. The duration is one constant.
- No step starts while another one is moving. Afterwards the rule is simply checked again. The target
  is always taken from the row that is current at that moment, so even very dense text cannot fall
  behind.
- After a manual scroll no step starts for a grace period of 2 s (a constant).
  Otherwise the text could jump away at once, for example when the user grabs it during a step and
  the current row is still past the mark on release.
- The start position is set instantly when the presenter opens, before Start is tapped. The text is
  at the top and the current row moves down from there, so the first step comes later than the
  following ones. If an explicit timestamp of 0 is on a line further down, the presenter opens with
  that line at the upper third (or at the top, if it is already above the lower third there).
- After the last timestamp the text stands still.

A timestamped line is therefore not at a fixed height at its time. It is visible, above the lower
third, or is just being scrolled up.

#### Driving the scroll

- A `CADisplayLink` on the main run loop in `.common` mode runs as long as the presenter is visible,
  also before Start and while paused. Each frame it checks for the end of an interaction and asks the
  stepper whether a step is due. It writes `contentOffset` (directly, `animated: false`) only while a
  step is moving. The clock is injectable so tests can drive time deterministically.
- The display link is created with `CADisplayLink(target:selector:)` (`UIScreen.displayLink` is
  deprecated in iOS 27). It asks for up to 120 Hz while a step is moving and 60 Hz otherwise, via
  `preferredFrameRateRange`. The Info.plist key `CADisableMinimumFrameDurationOnPhone` allows more
  than 60 Hz on iPhone.
- Elapsed time uses a monotonic clock (`ContinuousClock`), starts with the Start button and excludes
  paused time.

#### Manual scrolling

The user may scroll at any time, also during a step, which is then cancelled. No step starts while
the user interacts, the clock keeps running, and the system's deceleration runs untouched. An
interaction is detected in two ways:

- Touch and trackpad: `isTracking`, `isDragging` or `isDecelerating` is true. This also covers a
  finger that only rests on the screen without dragging.
- Mouse wheel, scroll bar and keyboard scrolling with accessories on iPad, which may not set those
  flags: `scrollViewDidScroll` reports an offset that the display link did not write. Offset changes
  caused by relayout (see below) do not count. It ends once the offset has not changed for 0.2 s.

The display link checks each frame whether the interaction is over. The session then rebases by
adjusting its in-memory timestamps:

- The session keeps the note's anchors and a single cumulative time shift $\delta$ (initially 0). A
  line's effective timestamp is $t_k + \delta$, so the current position at elapsed time $e$ is
  $R(e - \delta)$.
- "Now" keeps its height on the screen while the text moves underneath. For this the session tracks a
  *virtual position* $V$:
  - When an interaction begins, $V = R(e - \delta)$ if the schedule is active, and the schedule
    time $e - \delta$ of that moment is remembered as the *held time*. If it is inactive (see below),
    $V$ and the held time keep their previous values.
  - While the text is scrolled, every change of the offset is added to $V$.
  - At rest, at elapsed time $t^*$: if $V$ is within the range of the anchors, the schedule is active
    with $\delta = t^* - \text{time}(V)$. On the first row with a wait, $\text{time}(V)$ is the time
    of the wait closest to the held time: a tap or a scroll away and back during the wait continues
    it where it was, and scrolling back to the top from further down does not repeat it. $V$ within
    half a point of either end of the range counts as that end, since offsets are rounded to pixels.
    Otherwise it is inactive: $\delta$ is not changed, no steps start, and $V$ is kept, so that
    scrolling back later returns to exactly the right place.
- The range is left when scrolling below the last timestamped line or above a line with timestamp 0.
- So scrolling ahead moves upcoming timestamps earlier, scrolling back pushes them later, by exactly
  the text that was scrolled, and the intervals between upcoming timestamps stay the same. A small
  nudge has a small effect.
- Time spent touching the text does not count: holding a finger on it holds the schedule.
- Scrolling to the very top is no special case: the current row keeps its height on the screen and is
  then somewhere on the first screen, not necessarily the first row. To start over, close and reopen
  the presenter.

The adjusted timestamps live only in the presenter session (base anchors plus the session shift);
leaving presenter mode discards them and the stored note keeps the original timestamps. Re-entering
presenter mode starts again from the stored values with $\delta = 0$.

#### Top bar touch and other details

- The presenter scroll view sets `scrollsToTop = false` (and its delegate returns `false` from
  `scrollViewShouldScrollToTop`) so tapping the status bar does not jump to the top, as it normally
  would. The custom top bar's Done button and elapsed clock live above the text view and are not part
  of the scroll view.
- Rotation, window or Split View resizing on iPad and changes of the presenter's text size rewrap the text, so an old offset no longer means the same line. They recompute rows and anchors but keep
  $\delta$ and never rebase. The current row keeps its relative height on the screen, limited to the
  range from upper to lower third unless the text is at the top; a step that was moving ends there
  with the row at the upper third. If the schedule is inactive, the topmost visible line is kept in
  place instead, and $V$ is converted to the new layout: it stays at the same character, or at the
  same distance below the text.
- Notes without any timestamps can still be presented; the view simply stands still and is scrolled
  by hand.
- Exiting presenter returns to the editor with the note unchanged.

### Mac specifics

- Platform-specific files are wrapped in `#if os(iOS)` or `#if os(macOS)` as a whole, since every
  file of a multiplatform target is compiled for both. The pure presenter types
  (`PresentationTimeline`, `ScrollStepper`, `PresenterSession`) stay unguarded, so their tests also
  run on the Mac.
- One multiplatform target with native macOS as a destination, macOS 27+, and the same bundle ID, so
  all devices use the same iCloud container. Mac Catalyst and "Designed for iPad" on the Mac are
  turned off, otherwise the iPad version with presenter mode would also be offered there.
- The Mac app needs the App Sandbox with outgoing network access and, for sync, the iCloud and push
  notification entitlements.
- Shared with iOS: models, storage and sync, notes list, line reconciliation, conflict check,
  Markdown styling (fonts and colours through small platform aliases), line geometry
  (`NSTextLayoutManager` exists on both), gutter views and popover.
- Written for the Mac: the `NSTextView` wrapper and its delegate. Automatic quote, dash and text
  replacements arrive as ordinary edits and go through the reconciler.
- There is no Present button. Conflicting timestamps are still shown in red, so a talk is ready when
  it reaches the iPhone or iPad.
- Menu commands with shortcuts: New Note (⌘N) and Add/Edit Timestamp (⌘T). They also work with a
  hardware keyboard on iPad.

## Milestones

### M0 — Presenter spike

- Raise the deployment target in the Xcode project and the README from iOS 18 to iOS 27.
- Throwaway-quality presenter with a hard-coded note and timestamps: TextKit 2 text view, current row
  estimate, steps, manual scroll and rebase. No storage or editor.
- Check on a real iPhone and iPad: readability while actually speaking, smoothness and duration of a
  step, grace period after a manual scroll, size of the reading zone (also in landscape on iPhone,
  where only a few rows fit), exact line positions, rotation and window resizing, a manual scroll
  during playback by touch, trackpad and mouse wheel.
- Also check there: a step runs at 120 Hz on an iPhone with a 120 Hz display, and leaving the app
  during a talk and returning continues it at the right place.
- Check TextKit 2 with a long note and mixed fonts: every row's position computed up front matches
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
  pending save, title/preview derivation, a blank note is not saved before its first edit.
- Sync smoke test, about ten minutes and thrown away afterwards: with a development container and
  sync turned on once, a note created on one device appears on a second one, and `HistoryObserver`
  reports it through the `@ModelActor` repository. The steps are in
  `docs/sync-smoke-test.md`. This needs the Apple Developer account access of M5 already here, and
  shows problems of SwiftData with CloudKit before four milestones are built on it. Without that access the test moves to the start of M5 and M1 is not blocked.

**Done when:** notes can be created, edited, deleted and survive relaunch on iPhone, iPad and Mac.

### M2 — Custom Markdown editor

- Replace `TextEditor` with `MarkdownTextView` + `EditorCoordinator` + `LineGeometry`, first on iOS,
  then the `NSTextView` version for the Mac. Both are created with `usingTextLayoutManager: true`, so
  TextKit 2 does not depend on a default.
- Implement `MarkdownStyler` for the editor subset and wire styling to changed lines.
- Implement `LineIdentityReconciler` with all edit/join/split/undo/cut-paste rules and tests. Edits
  come from the text storage delegate; other line breaks are normalised to `\n` right after the edit.
  Check on a device that this and the edit are undone and redone together, for each input source.
- Guardrails: never reset text while editing, styling does not touch characters or undo history.

**Done when:** editing feels the same as M1, line IDs are tracked correctly across edits, styling
renders, and reconciler tests pass, on iPhone, iPad and Mac.

### M3 — Gutter and timestamps

- `NoteEditorModel` timestamp operations, `TimestampConflicts` with tests, `GutterView` positioned
  from coordinator geometry, focused-line tracking, add button, chips, red conflict chips, undo,
  `TimestampPopover` add/edit/remove with validation.
- Persistence of timestamps through the normal save path, `TalkTimestamp` parsing/formatting tests,
  accessibility labels.

**Done when:** timestamps can be added, edited and removed on any line, stay attached through edits
and relaunch, and only the focused line offers the add button. Unit tests pass.

### M4 — Presenter mode

- `PresentationTimeline` (anchors, `position(at:)`, `time(at:)`, rebase) and `ScrollStepper` (reading
  zone, step target, easing) with tests.
- `PresenterSession` with session-only timestamp shifts; test that exiting leaves the note unchanged.
- `PresenterController`: injectable clock, display link loop, running and cancelling steps,
  manual-scroll detection and rebase, `scrollsToTop` suppression, geometry-change handling, keeping
  the display awake.
- `PresenterScreen` with rendered Markdown, elapsed clock, schedule shift, Start/Pause, text size and
  Done button; the talk continues while the app is in the background;
  Present button in editor toolbar with the conflict check and alert; presenter rendering shares
  `MarkdownStyler`.

**Done when:** the text stands still while the current row is above the lower third and then moves
smoothly so that this row is one third down the screen, up to and including the last row; every
timestamped line is visible at its time; manual scrolling ahead/behind shifts upcoming timing
accordingly and the top bar shows the shift; status bar taps do not scroll to top, a note with conflicts cannot be presented, and
exit restores the original note/timestamps.

### M5 — iCloud sync

- Add the iCloud (CloudKit) and Background Modes (remote notifications) capabilities and a container;
  this needs admin access to the Apple Developer account. Turn sync on in the model configuration.
- Initialise the CloudKit development schema, review it, and promote it to production before the
  first TestFlight or App Store build.
- Handle external changes in `NotesStore` and the open editor as described under sync behaviour.
- Sync status in the note list, from the source that the smoke test has shown to work.

**Done when:** creating, editing and deleting notes, including timestamps, on one device shows up on
another; offline edits sync later; typing is never interrupted by an incoming change; the sync
status shows when a change from another device has arrived.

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
- `LineGeometryTests` (iOS): a real text view with a long note of wrapped lines and mixed fonts.
  Scrolling through it shows every row within 1 pt of where it was measured up front, and the content
  height does not change, for iPhone portrait and landscape and iPad widths and several text sizes.
  This replaces the position check of M0.
- `LineIdentityReconcilerTests`: typing, split, Return at line start, join, multi-line
  replace/paste/delete, cut and paste, undo restore, pasted text with `\r\n`, U+2028 and U+2029.
- `NotesStoreTests`: create/delete/order, debounce and flush, ordered writes, delete with a pending
  save, reload after restart, external changes with and without unsaved local edits, remote delete,
  own saves are not reported as external changes, a blank note is not saved. The cases with
  external changes and remote deletes are added in M5 together with that behaviour; until then
  `NotesRepositoryTests` covers which changes the repository reports.
- `PresenterRendererTests`: markers are hidden, code is kept, every source line stays one paragraph,
  fonts and indentation.
- `PresenterControllerTests` (iOS): a real text view with a clock and frames controlled by the test:
  stands still and steps in 1.2 s, pause, manual scroll and the shift shown, rotation and text size,
  return from the background, a new layout after a shift or with missing rows, no scroll to top.
- `EditorTextViewTests`: a real text view in a window on iOS and macOS uses TextKit 2, and edits, other
  line breaks, undo and redo reach the note with the right timestamps; timestamps are
  undone in order with the text; only the focused line offers the add button; the first conflict is shown; a new note gets the focus; on
  iOS the caret stays visible when the view gets smaller; on the Mac the text fills the scroll view.
- `MarkdownStylerTests`: editor styling keeps source characters, code fence changes restyle following
  lines; prefixes and the start of the text of a line.
- `TimestampDraftTests`: digits only, steps from an empty field, limits, messages.
- `GutterItemTests`: which lines have an item, position at the first row, no overlap, labels.
- `TimestampConflictsTests`: single typo too low or too high, duplicate, equally large sets
  (`[2, 3, 1, 2]` keeps the first two), no conflicts, message direction for too low and too high.
- `PresentationTimelineTests`: exact anchor hits, linear in between, start and end hold, explicit
  timestamp 0, rejected conflicts, inversion round-trips, rebase cases (forward, backward, small
  nudge) and gap preservation, a timestamp above 0 on the first line (wait on the first row, inverse
  closest to the reference time).
- `ScrollStepperTests`: stands still inside the zone, steps exactly at the lower third, lands at the
  upper third, last row reaches the upper third, long wrapped paragraph steps by row, dense text
  never falls behind, no overlapping steps, cancelled step, no step during the grace period after a
  manual scroll, current row exactly between two rows, start position with timestamp 0 further down,
  geometry change keeps the schedule time.
- `PresenterSessionTests`: a note with conflicts is refused; scrolling to the top rewinds partially
  as the formula says; scrolling below the last timestamped line and back, in one and in several
  scrolls, returns to the original position, likewise above a line with timestamp 0; no steps while
  inactive; $V$ survives a layout change; timestamp shifts are session-only; note snapshot unchanged
  after exit; a tap during the wait on the first row continues the wait, and scrolling back to the
  top from further down does not repeat it; shift display: hidden below 30 s, rounding at 89 s and
  90 s, sign for scrolling ahead and back, dash while inactive, hidden without timestamps.

Manual QA checklist (iPhone, iPad and Mac):

- Create, edit, switch, delete notes; autosave survives app relaunch and backgrounding.
- Gutter add button appears only on the focused line and moves with the caret; popover add/edit/
  remove; invalid input rejected; conflicts shown in red; keyboard does not hide the field.
- Gutter chips move exactly with the text while scrolling fast, on iPhone, iPad and Mac.
- Undo and redo after adding, changing and removing a timestamp, mixed with text edits.
- Timestamps stay on the right lines when inserting above, splitting, joining, pasting and deleting,
  and also after dictation, autocorrection, Writing Tools, drag and drop, and pasting text from
  Word or Pages.
- Sync between iPhone, iPad and Mac (real devices): create, edit, delete, offline edits, incoming
  change while the note is open; the sync status follows; a new blank note does not appear on the
  other devices.
- Present is refused with an alert while conflicts exist and works once they are corrected.
- Presenter (iPhone and iPad): Start/Pause, text size, screen stays awake, text stands still while
  reading, steps are smooth and end in the upper third, rotation keeps the schedule, manual scroll
  forward/back then resume and the shift in the top bar matches, leaving the app and returning
  continues the talk at the right place, top status-bar tap does not jump to top, Done exits without changing
  timestamps, re-entering starts from original values.
- Mac: menu shortcuts, no Present button, gutter follows scrolling and window resizing, a talk
  written on the Mac can be presented on iPhone and iPad after syncing.

## Open questions

1. **Unfocused timestamps:** default shows chips on all timestamped lines (dimmed). Should they only
   appear for the focused line as literally specified? Easy to flip in `GutterView` filtering.
2. **Text after the last timestamp:** default holds at the last timestamped line, so longer text
   below it needs manual scrolling. Hint in the editor to add a timestamp near the end instead?
3. **Markdown rendering:** line-based subset renderer without dependencies (default) vs adding
   `swift-markdown` for full CommonMark in presenter mode.
4. **Delete UX:** confirmation dialog immediately (default) vs a Recently Deleted folder later.
