import SwiftUI

/// Temporary: opens the test screen. Goes away with it in M5.
struct TestMenu: View {
    @State private var isTestingSync = false

    var body: some View {
        Menu("Tests", systemImage: "testtube.2") {
            Button("iCloud Sync Test") { isTestingSync = true }
        }
        .sheet(isPresented: $isTestingSync) { SyncTestView() }
    }
}
