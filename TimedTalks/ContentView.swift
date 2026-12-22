import SwiftUI

/// M0 only: picks a hard-coded note to present. Replaced by the notes list in M1.
struct ContentView: View {
    @State private var presentedNote: SampleNote?

    var body: some View {
        NavigationStack {
            List(SampleNote.all) { note in
                Button {
                    presentedNote = note
                } label: {
                    VStack(alignment: .leading) {
                        Text(note.title).font(.headline)
                        Text(note.detail).foregroundStyle(.secondary)
                    }
                }
                .tint(.primary)
            }
            .navigationTitle("Presenter Test")
        }
        .fullScreenCover(item: $presentedNote) { PresenterScreen(note: $0) }
    }
}

#Preview {
    ContentView()
}
