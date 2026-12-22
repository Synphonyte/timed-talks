#if os(iOS)
import SwiftUI

/// M0 only: picks a hard-coded note to present. Reachable from the notes list until M4 replaces it.
struct PresenterTestView: View {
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
    PresenterTestView()
}
#endif
