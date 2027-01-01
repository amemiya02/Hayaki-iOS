import HayakiAppearance
import SwiftUI

/// The values a slider setting takes: the multiples of a step within bounds.
struct SliderSteps: Sendable {
    let bounds: ClosedRange<Int>
    let step: Int

    static let swipeSensitivity = SliderSteps(bounds: 50...200, step: 5)
    static let cardZoom = SliderSteps(bounds: 10...300, step: 10)
    static let imageZoom = SliderSteps(bounds: 50...300, step: 10)
    static let answerButtonSize = SliderSteps(bounds: 100...200, step: 10)
    static let minimumPress = SliderSteps(bounds: 0...2000, step: 50)
    static let doubleTap = SliderSteps(bounds: 0...1000, step: 50)

    /// The next multiple above `value`: from 130 in steps of 50, 150.
    func above(_ value: Int) -> Int { clamped((value / step + 1) * step) }

    /// The next multiple below `value`: from 130 in steps of 50, 100.
    func below(_ value: Int) -> Int { clamped((value - 1) / step * step) }

    /// The multiple closest to where the slider was let go.
    func nearest(to value: Double) -> Int { clamped(Int((value / Double(step)).rounded()) * step) }

    private func clamped(_ value: Int) -> Int { min(max(value, bounds.lowerBound), bounds.upperBound) }
}

/// A setting chosen on a slider: its name and value, then the slider over the
/// width of the row, between minus and plus for a step at a time. A value
/// between two steps, which earlier versions could save, is shown and kept
/// until the learner moves the slider or presses minus or plus.
struct ReviewerSliderRow<Preview: View>: View {
    enum Unit {
        case percent, milliseconds
    }

    let title: String
    @Binding var value: Int
    let steps: SliderSteps
    let unit: Unit
    /// What the setting looks like at this value, below the slider.
    @ViewBuilder let preview: Preview

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    Text(title)
                    Spacer(minLength: 12)
                    valueText
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    valueText
                }
            }
            // The slider says both.
            .accessibilityHidden(true)
            HStack(spacing: 0) {
                stepButton("minus", alignment: .leading, to: steps.below(value))
                    .accessibilityLabel(Text("Decrease \(title)", bundle: .module, comment: "VoiceOver label of the minus beside a slider in Reviewer settings; the setting's name, such as \"Card Zoom\"."))
                // Given the step, the slider would draw a mark for each of
                // up to forty values.
                Slider(
                    value: Binding(get: { Double(value) }, set: { value = steps.nearest(to: $0) }),
                    in: Double(steps.bounds.lowerBound)...Double(steps.bounds.upperBound)
                ) {
                    Text(title)
                }
                .labelsHidden()
                .accessibilityValue(Text(verbatim: spokenValue))
                stepButton("plus", alignment: .trailing, to: steps.above(value))
                    .accessibilityLabel(Text("Increase \(title)", bundle: .module, comment: "VoiceOver label of the plus beside a slider in Reviewer settings; the setting's name, such as \"Card Zoom\"."))
            }
            preview
        }
    }

    private var valueText: some View {
        Group {
            switch unit {
            case .percent: Text(Double(value) / 100, format: .percent)
            case .milliseconds: Text("\(value) ms", bundle: .module)
            }
        }
        .foregroundStyle(SemanticColor.secondaryInk)
        .hayakiNumeric()
    }

    private var spokenValue: String {
        switch unit {
        case .percent: (Double(value) / 100).formatted(.percent)
        case .milliseconds: Duration.milliseconds(value).formatted(.units(allowed: [.milliseconds], width: .wide))
        }
    }

    private func stepButton(_ symbol: String, alignment: Alignment, to next: Int) -> some View {
        Button {
            value = next
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                // Larger, it would fill its place up to the slider.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 44, height: 44, alignment: alignment)
                .contentShape(.rect)
        }
        // Each button of the row takes its own taps.
        .buttonStyle(.borderless)
        .disabled(next == value)
    }
}

extension ReviewerSliderRow where Preview == EmptyView {
    init(title: String, value: Binding<Int>, steps: SliderSteps, unit: Unit) {
        self.init(title: title, value: value, steps: steps, unit: unit) { EmptyView() }
    }
}

/// A line of text at the size the learner's Card Zoom gives a card's text:
/// 20 points at 100%, Anki's own size for a new note type, times the card's
/// own factor for the learner's text size.
struct CardZoomPreview: View {
    let zoom: Double
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Text("Sample Text", bundle: .module, comment: "Reviewer settings: one line under Card Zoom that shows how large a card's text is at the chosen zoom.")
            // The body is 17 points at the default text size.
            .font(.body.scaled(by: zoom * dynamicTypeSize.cardZoom * 20 / 17))
            .dynamicTypeSize(.large)
            .lineLimit(1)
            .padding(.vertical, 4)
            .accessibilityHidden(true)
    }
}

/// The rating buttons as the answer bar shows them at the learner's Answer
/// Button Size. They do nothing here.
struct RatingButtonsPreview: View {
    let scale: Double
    let hideHardAndEasy: Bool

    var body: some View {
        RatingButtons(hideHardAndEasy: hideHardAndEasy, scale: scale, intervals: nil) { _ in }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .padding(.vertical, 4)
    }
}
