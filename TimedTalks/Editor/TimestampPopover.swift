import SwiftUI

/// Adds, changes or removes the timestamp of one line.
struct TimestampPopover: View {
    enum Result: Equatable {
        case save(TalkTimestamp)
        case remove
        case cancel
    }

    @State var draft: TimestampDraft
    let finish: @MainActor (Result) -> Void

    @State private var selection: TextSelection?
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Line \(draft.lineIndex + 1)")
                .font(.headline)

            HStack {
                TextField("Minutes", text: $draft.text, selection: $selection, prompt: Text("Minutes"))
                    .textFieldStyle(.roundedBorder)
                    .monospacedDigit()
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .focused($isFieldFocused)
                    .onSubmit(save)
                    .accessibilityLabel("Minutes for line \(draft.lineIndex + 1)")
                Text("min")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Stepper("Minutes", onIncrement: step(by: 1), onDecrement: step(by: -1))
                    .labelsHidden()
            }

            if let message = draft.problem ?? draft.conflict?.message {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                if draft.existing != nil {
                    Button("Remove", role: .destructive) { finish(.remove) }
                        .accessibilityLabel("Remove timestamp")
                }
                Spacer()
                Button("Cancel", role: .cancel) { finish(.cancel) }
                    .keyboardShortcut(.cancelAction)
                Button(draft.existing == nil ? "Add" : "Save", action: save)
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.timestamp == nil)
            }
        }
        .padding()
        .frame(minWidth: 280, idealWidth: 300, maxWidth: 360)
        .onChange(of: draft.text) { old, new in
            if !TimestampDraft.accepts(new) {
                selection = nil
                draft.text = old
            }
        }
        .onAppear {
            isFieldFocused = true
            // Typing replaces the old value.
            if !draft.text.isEmpty {
                selection = TextSelection(range: draft.text.startIndex..<draft.text.endIndex)
            }
        }
    }

    private func save() {
        if let timestamp = draft.timestamp { finish(.save(timestamp)) }
    }

    /// `nil` turns this side of the stepper off.
    private func step(by step: Int) -> (() -> Void)? {
        guard let timestamp = draft.timestamp(steppedBy: step) else { return nil }
        return {
            // It would point into the old text.
            selection = nil
            draft.text = String(timestamp.minutes)
        }
    }
}
