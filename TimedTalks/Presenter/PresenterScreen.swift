#if os(iOS)
import SwiftUI

struct PresenterScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller: PresenterController
    @State private var isTuning = false
    @State private var showsRowLines = false

    @AppStorage("presenterTextSize") private var textSize = 28.0
    @AppStorage("tuning.stepDuration") private var stepDuration = ScrollStepperConfiguration().stepDuration
    @AppStorage("tuning.gracePeriod") private var gracePeriod = ScrollStepperConfiguration().gracePeriod
    @AppStorage("tuning.upperMark") private var upperMark = Double(ScrollStepperConfiguration().upperMark)
    @AppStorage("tuning.lowerMark") private var lowerMark = Double(ScrollStepperConfiguration().lowerMark)

    init(note: SampleNote) {
        _controller = State(initialValue: PresenterController(note: note))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            if let problem = controller.problem {
                ContentUnavailableView(problem, systemImage: "exclamationmark.triangle")
            } else {
                PresenterText(controller: controller)
            }
        }
        .background(Color(uiColor: .systemBackground))
        .onChange(of: configuration.wrappedValue, initial: true) { apply() }
        .onChange(of: textSize) { apply() }
        .onChange(of: showsRowLines) { controller.showsRowLines = showsRowLines }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onChange(of: scenePhase) {
            if scenePhase == .active { UIApplication.shared.isIdleTimerDisabled = true }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sheet(isPresented: $isTuning) {
            TuningView(controller: controller, configuration: configuration, showsRowLines: $showsRowLines)
        }
    }

    private var topBar: some View {
        HStack(spacing: 20) {
            Text(elapsedText)
                .font(.title2.monospacedDigit())
                .accessibilityLabel("Elapsed time")
                .accessibilityValue(elapsedText)
            Button(controller.isRunning ? "Pause" : "Start",
                   systemImage: controller.isRunning ? "pause.fill" : "play.fill") {
                controller.toggleRunning()
            }
            .disabled(controller.isCheckingPositions || controller.problem != nil)
            Spacer()
            Button("Smaller Text", systemImage: "textformat.size.smaller") { textSize -= 2 }
                .disabled(textSize <= 16)
            Button("Larger Text", systemImage: "textformat.size.larger") { textSize += 2 }
                .disabled(textSize >= 72)
            Button("Tuning", systemImage: "slider.horizontal.3") { isTuning = true }
            Button("Done") {
                isTuning = false
                dismiss()
            }
            .labelStyle(.titleOnly)
        }
        .labelStyle(.iconOnly)
        .font(.title3)
        .padding(.horizontal, 16)
        .frame(height: 48)
    }

    private var elapsedText: String {
        let seconds = controller.elapsedSeconds
        return "\(seconds / 60):" + (seconds % 60).formatted(.number.precision(.integerLength(2)))
    }

    private var configuration: Binding<ScrollStepperConfiguration> {
        Binding {
            ScrollStepperConfiguration(
                stepDuration: stepDuration, gracePeriod: gracePeriod, upperMark: upperMark, lowerMark: lowerMark)
        } set: {
            stepDuration = $0.stepDuration
            gracePeriod = $0.gracePeriod
            upperMark = $0.upperMark
            lowerMark = $0.lowerMark
        }
    }

    private func apply() {
        controller.apply(configuration.wrappedValue, textSize: textSize)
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
