import SwiftUI

struct NoteRowView: View {
    let note: StoredNote

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch note {
            case .readable(let note):
                Text(note.title).font(.headline)
                HStack(alignment: .firstTextBaseline) {
                    date(note.modifiedAt)
                    Text(note.preview.isEmpty ? String(localized: "No additional text") : note.preview)
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            case .unreadable(let note):
                Label("Unreadable Note", systemImage: "exclamationmark.triangle").font(.headline)
                date(note.modifiedAt).font(.subheadline)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// The time for today, otherwise the day.
    private func date(_ date: Date) -> Text {
        Calendar.current.isDateInToday(date)
            ? Text(date, format: .dateTime.hour().minute())
            : Text(date, format: .dateTime.year(.twoDigits).month(.defaultDigits).day())
    }
}
