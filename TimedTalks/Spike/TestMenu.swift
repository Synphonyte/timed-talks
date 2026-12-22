import SwiftUI

/// Temporary: opens the test screens. Goes away with them, at the latest in M5.
struct TestMenu: View {
    private enum Screen: Identifiable {
        case presenter, sync
        var id: Self { self }
    }

    @State private var screen: Screen?

    var body: some View {
        Menu("Tests", systemImage: "testtube.2") {
            #if os(iOS)
            Button("Presenter Test") { screen = .presenter }
            #endif
            Button("iCloud Sync Test") { screen = .sync }
        }
        .sheet(item: $screen) { screen in
            switch screen {
            case .presenter:
                #if os(iOS)
                PresenterTestView()
                #else
                EmptyView()
                #endif
            case .sync:
                SyncTestView()
            }
        }
    }
}
