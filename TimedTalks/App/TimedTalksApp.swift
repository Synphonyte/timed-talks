import SwiftUI

@main
struct TimedTalksApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    #endif
    @State private var store = NotesStore { try await SwiftDataNotesRepository.openDefault() }

    var body: some Scene {
        // A second window could edit the same note, and the two would overwrite each other. On iPad
        // the Info.plist rules it out.
        #if os(macOS)
        Window("Timed Talks", id: "main") {
            RootView(store: store)
                .onAppear { appDelegate.store = store }
        }
        .defaultSize(width: 900, height: 640)
        #else
        WindowGroup {
            RootView(store: store)
        }
        #endif
    }
}
