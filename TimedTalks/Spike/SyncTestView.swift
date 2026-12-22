import CoreData
import SwiftData
import SwiftUI

/// M1 only: checks that SwiftData, iCloud and `HistoryObserver` work together, with a data store of
/// its own. The steps are in docs/sync-smoke-test.md.
struct SyncTestView: View {
    /// Must be the container that is selected in Signing & Capabilities.
    private static let cloudContainer = "iCloud.com.synphonyte.TimedTalks"

    @Environment(\.dismiss) private var dismiss
    @State private var repository: SwiftDataNotesRepository?
    @State private var isRunning = false
    @State private var log: [String] = []
    /// The titles by ID, to check that a reported deletion names a known note.
    @State private var titles: [Note.ID: String] = [:]
    /// The note added or received last, which the buttons change.
    @State private var note: Note?
    /// Whether SwiftData posts these is not documented, but the sync status of M5 depends on it.
    @State private var eventCount = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if isRunning {
                        Button("Add Note") { addNote() }.disabled(repository == nil)
                        Button("Edit Latest Note") { editNote() }.disabled(note == nil)
                        Button("Delete Latest Note") { deleteNote() }.disabled(note == nil)
                    } else {
                        Button("Start") { isRunning = true }
                    }
                } footer: {
                    Text("Start stops the app if the iCloud capability has not been added in Xcode. "
                        + "Your own notes are not touched.")
                }
                Section {
                    LabeledContent("Sync notifications received", value: "\(eventCount)")
                }
                Section("Log, latest first") {
                    ForEach(Array(log.enumerated().reversed()), id: \.offset) { Text($0.element).font(.callout) }
                }
            }
            .navigationTitle("iCloud Sync Test")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 480)
        #endif
        .task(id: isRunning) { await run() }
        .onReceive(NotificationCenter.default.publisher(
            for: NSPersistentCloudKitContainer.eventChangedNotification).receive(on: DispatchQueue.main)
        ) { showEvent($0) }
    }

    private func run() async {
        guard isRunning else { return }
        do {
            let repository = try await SwiftDataNotesRepository.open(
                ModelConfiguration("SyncTest", cloudKitDatabase: .private(Self.cloudContainer)))
            let stored = try await repository.loadAll()
            write("Opened with \(stored.count) notes")
            for case .readable(let note) in stored.sorted(by: { $0.modifiedAt < $1.modifiedAt }) { remember(note) }
            let changes = try await repository.externalChanges()
            self.repository = repository
            for await change in changes {
                switch change {
                case .changed(.readable(let note)):
                    write("✅ \(titles[note.id] == nil ? "Received from" : "Changed on") another device: \(note.title)")
                    remember(note)
                case .changed(.unreadable): write("❌ Received an unreadable note")
                case .deleted(let id):
                    if let title = titles[id] {
                        write("✅ Deleted on another device: \(title)")
                    } else {
                        write("❌ Deleted on another device, but the ID is unknown: \(id)")
                    }
                    if note?.id == id { note = nil }
                }
            }
        } catch {
            write("❌ \(error)")
        }
    }

    private func remember(_ note: Note) {
        self.note = note
        titles[note.id] = note.title
    }

    private func addNote() {
        let title = "Test at \(Date.now.formatted(date: .omitted, time: .standard))"
        let new = Note(lines: [NoteLine(text: title, timestamp: TalkTimestamp(minutes: 1))])
        remember(new)
        perform("Added here: \(title)") { try await $0.save(new) }
    }

    private func editNote() {
        guard var edited = note else { return }
        edited.replaceText(with: edited.markdown + " (edited)")
        edited.modifiedAt = .now
        remember(edited)
        perform("Edited here: \(edited.title)") { [edited] in try await $0.save(edited) }
    }

    private func deleteNote() {
        guard let deleted = note else { return }
        note = nil
        perform("Deleted here: \(deleted.title)") { try await $0.delete(id: deleted.id) }
    }

    private func perform(
        _ message: String, _ action: @escaping @Sendable (SwiftDataNotesRepository) async throws -> Void
    ) {
        guard let repository else { return }
        Task {
            do {
                try await action(repository)
                write(message)
            } catch {
                write("❌ \(error)")
            }
        }
    }

    private func showEvent(_ notification: Notification) {
        let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
        guard let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event
        else { return }
        eventCount += 1
        // Posted when an event begins and again when it ends.
        guard event.endDate != nil else { return }
        let name = switch event.type {
        case .setup: "Setup"
        case .import: "Import"
        case .export: "Export"
        @unknown default: "Event"
        }
        write(event.succeeded ? "\(name) finished" : "❌ \(name) failed: \(event.error.map { "\($0)" } ?? "no reason")")
    }

    private func write(_ text: String) {
        log.append("\(Date.now.formatted(date: .omitted, time: .standard))  \(text)")
    }
}
