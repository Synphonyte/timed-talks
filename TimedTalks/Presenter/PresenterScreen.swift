#if os(iOS)
import SwiftUI

/// Presents a snapshot of a note. Nothing that happens here changes the note.
struct PresenterScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller: PresenterController

    @AppStorage("presenterTextSize") private var textSize = 28.0
    private static let textSizes = 16.0...72.0

    init(note: Note) {
        _controller = State(initialValue: PresenterController(note: note))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            // The text stays in place behind a problem, since its next layout may solve it.
            PresenterText(controller: controller)
                .opacity(controller.problem == nil ? 1 : 0)
                .allowsHitTesting(controller.problem == nil)
                .accessibilityHidden(controller.problem != nil)
                .overlay {
                    if let problem = controller.problem {
                        ContentUnavailableView(problem, systemImage: "exclamationmark.triangle")
                    }
                }
        }
        .background(Color(uiColor: .systemBackground))
        .onChange(of: textSize, initial: true) { controller.setTextSize(textSize) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onChange(of: scenePhase) {
            if scenePhase == .active { UIApplication.shared.isIdleTimerDisabled = true }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(elapsedText)
                    .font(.title2.monospacedDigit())
                    .accessibilityLabel("Elapsed time")
                    .accessibilityValue(elapsedText)
                if let shift = controller.shiftDisplay.label {
                    Text(shift)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(controller.shiftDisplay.accessibilityLabel)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            button(controller.isRunning ? "Pause" : "Start",
                   systemImage: controller.isRunning ? "pause.fill" : "play.fill") {
                controller.toggleRunning()
            }
            .disabled(controller.problem != nil)
            Spacer(minLength: 0)
            button("Smaller Text", systemImage: "textformat.size.smaller") { changeTextSize(by: -2) }
                .disabled(textSize <= Self.textSizes.lowerBound)
            button("Larger Text", systemImage: "textformat.size.larger") { changeTextSize(by: 2) }
                .disabled(textSize >= Self.textSizes.upperBound)
            Button("Done") { dismiss() }
                .fixedSize()
        }
        .font(.title3)
        .padding(.horizontal, 16)
        .frame(height: 48)
        // The bar has to fit on a small iPhone.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// An icon that is large enough to be hit without looking closely.
    private func button(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
    }

    private func changeTextSize(by change: Double) {
        textSize = min(max(textSize + change, Self.textSizes.lowerBound), Self.textSizes.upperBound)
    }

    private var elapsedText: String {
        let seconds = controller.elapsedSeconds
        return "\(seconds / 60):" + (seconds % 60).formatted(.number.precision(.integerLength(2)))
    }
}

private struct PresenterText: UIViewRepresentable {
    let controller: PresenterController

    func makeCoordinator() -> PresenterController { controller }

    func makeUIView(context: Context) -> PresenterTextView {
        let textView = PresenterTextView(usingTextLayoutManager: true)
        controller.attach(textView)
        controller.startDisplayLink()
        return textView
    }

    func updateUIView(_ textView: PresenterTextView, context: Context) {}

    static func dismantleUIView(_ textView: PresenterTextView, coordinator: PresenterController) {
        coordinator.detach(textView)
    }
}
#endif
