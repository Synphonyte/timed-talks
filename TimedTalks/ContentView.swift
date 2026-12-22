import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("No Talks Yet", systemImage: "timer")
            } description: {
                Text("Timed Talks keeps track of your speaking time.")
            }
        }
    }
}

#Preview {
    ContentView()
}
