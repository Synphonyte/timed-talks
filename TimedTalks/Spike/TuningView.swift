#if os(iOS)
import SwiftUI

/// M0 only: the values to be tuned on real devices, and the position check.
struct TuningView: View {
    @Bindable var controller: PresenterController
    @Binding var configuration: ScrollStepperConfiguration
    @Binding var showsRowLines: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                section("Scrolling") {
                    slider("Step duration", value: $configuration.stepDuration, in: 0.2...2, step: 0.1) {
                        "\($0.formatted(.number.precision(.fractionLength(1)))) s"
                    }
                    Divider()
                    slider("Wait after manual scroll", value: $configuration.gracePeriod, in: 0...5, step: 0.5) {
                        "\($0.formatted(.number.precision(.fractionLength(1)))) s"
                    }
                    Divider()
                    slider("Step moves the line to", value: upperMark, in: 0.1...0.45, step: 0.01, format: percent)
                    Divider()
                    slider("Step starts at", value: lowerMark, in: 0.5...0.9, step: 0.01, format: percent)
                    Divider()
                    Button("Reset to Plan Values") { configuration = ScrollStepperConfiguration() }
                        .padding(.vertical, 10)
                }

                section(
                    "Row positions",
                    footer: "The check scrolls through the note once and only works while the clock is stopped. "
                        + "The results start over when the text is laid out again."
                ) {
                    Button(controller.isCheckingPositions ? "Checking…" : "Check All Positions") {
                        controller.checkPositions()
                    }
                    .disabled(controller.isRunning || controller.isCheckingPositions)
                    .padding(.vertical, 10)
                    if let check = controller.positionCheck {
                        Divider()
                        results(of: check)
                            .padding(.vertical, 10)
                    }
                    Divider()
                    Toggle("Show computed rows as lines", isOn: $showsRowLines)
                        .padding(.vertical, 10)
                }

                section("Schedule") {
                    Toggle("Show live values", isOn: $controller.showsReadout)
                        .padding(.vertical, 10)
                    if controller.showsReadout {
                        Divider()
                        Text(controller.readout)
                            .font(.callout.monospacedDigit())
                            .padding(.vertical, 10)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .presentationDetents([.medium, .large])
    }

    private func section<Content: View>(
        _ title: String, footer: String? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) { content() }
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func results(of check: PositionCheck) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if check.isComplete {
                Label(
                    check.isExact ? "Positions are exact" : "Positions are not exact",
                    systemImage: check.isExact ? "checkmark.circle.fill" : "xmark.octagon.fill"
                )
                .foregroundStyle(check.isExact ? .green : .red)
            }
            LabeledContent("Rows checked", value: "\(check.checkedRows.count) of \(check.layout.rows.count)")
            LabeledContent("Largest difference", value: points(check.largestDifference))
            LabeledContent("Rows broken differently", value: "\(check.unknownRows.count)")
            LabeledContent("Lines without a row", value: "\(check.missingLines.count)")
            LabeledContent("Content height difference", value: points(check.heightDifference))
            LabeledContent("Content height jumps", value: "\(check.heightChanges)")
            LabeledContent("Scrolls without touch", value: "\(check.scrollsWithoutTouch)")
        }
    }

    private var upperMark: Binding<Double> {
        Binding { Double(configuration.upperMark) } set: { configuration.upperMark = $0 }
    }

    private var lowerMark: Binding<Double> {
        Binding { Double(configuration.lowerMark) } set: { configuration.lowerMark = $0 }
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded())) % of the height" }

    private func points(_ value: CGFloat) -> String {
        "\(Double(value).formatted(.number.precision(.fractionLength(2)))) pt"
    }

    private func slider(
        _ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
        format: (Double) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(title, value: format(value.wrappedValue))
            Slider(value: value, in: range, step: step) { Text(title) }
        }
        .padding(.vertical, 10)
    }
}
#endif
