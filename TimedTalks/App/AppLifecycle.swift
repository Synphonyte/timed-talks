#if os(macOS)
import AppKit

/// Delays quitting until all notes are saved.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: NotesStore?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store else { return .terminateNow }
        Task {
            await store.flush()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
#else
import UIKit

extension NotesStore {
    /// Saves all notes and keeps the app running in the background until that is done.
    func flushInBackground() {
        let task = BackgroundTask()
        task.begin()
        Task {
            await flush()
            task.end()
        }
    }
}

@MainActor
private final class BackgroundTask {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    func begin() {
        identifier = UIApplication.shared.beginBackgroundTask { self.end() }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
#endif
