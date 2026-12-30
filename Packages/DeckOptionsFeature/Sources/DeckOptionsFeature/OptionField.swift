import HayakiAppearance
import SwiftUI

/// What the number in a field counts, shown after it.
enum OptionUnit {
    case days, seconds, percent

    func text(after number: Int) -> Text {
        switch self {
        // Not a plural of the catalog: those must hold the number, which the field shows.
        case .days: number == 1
            ? Text("day", bundle: .module, comment: "The unit after a field that holds 1.")
            : Text("days", bundle: .module, comment: "The unit after a field that holds any number but 1.")
        case .seconds: Text("s", bundle: .module, comment: "The unit seconds, after a number.")
        case .percent: Text(verbatim: "%")
        }
    }
}

struct NumberRow<Label: View>: View {
    @Binding var value: Int
    var unit: OptionUnit?
    let identifier: String
    @ViewBuilder let label: Label
    /// The digits as typed. The model gets each number as it is typed: a
    /// number pad has no Return key to commit it before Save is tapped.
    @State private var text = ""
    // Room for five digits at any text size, leaving the rest to the label.
    @ScaledMetric private var width = 80.0
    @FocusState private var isFocused: Bool

    var body: some View {
        OptionField(unit: unit, number: value, isFocused: $isFocused) {
            TextField(text: $text, prompt: Text(value, format: .number)) { label }
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier(identifier, isEnabled: !identifier.isEmpty)
                // Monospaced digits for limits, intervals and other numbers.
                .hayakiNumeric()
                .frame(maxWidth: width)
                .focused($isFocused)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .onAppear { text = String(value) }
                .onChange(of: text) { _, typed in
                    // The number the field was given is not an edit: it may be
                    // one from desktop Anki, larger than can be typed here.
                    if let number = Int(typed.filter(\.isASCII).filter(\.isNumber).prefix(9)), number != value { value = number }
                }
                // Shows the number as the model holds it: limited to what
                // Anki accepts, or another preset's after switching.
                .onChange(of: value) { _, number in
                    if !isFocused, Int(text) != number { text = String(number) }
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused { text = String(value) }
                }
        } label: {
            label
        }
    }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Float> {
    /// A decimal option as its field shows it. Without the limit, the error of
    /// a Float shows from 16 up: 17.299999 for the 17.3 that was typed.
    static var optionDecimal: Self { .number.grouping(.never).precision(.fractionLength(0...2)) }
}

struct DecimalOptionRow<Label: View>: View {
    @Binding var value: Float
    let unit: OptionUnit
    @ViewBuilder let label: Label
    @State private var draft = ""
    @ScaledMetric private var width = 90.0
    @FocusState private var isFocused: Bool

    private var scale: Float { unit == .percent ? 100 : 1 }
    private var format: FloatingPointFormatStyle<Float> { .optionDecimal }

    var body: some View {
        OptionField(unit: unit, number: Int(value * scale), isFocused: $isFocused) {
            TextField(text: $draft) { label }
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: width)
                .focused($isFocused)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .onAppear { updateDraft() }
                .onChange(of: draft) { _, draft in
                    if isFocused, let number = try? format.parseStrategy.parse(draft), number.isFinite {
                        value = number / scale
                    }
                }
                .onChange(of: value) { _, _ in
                    if !isFocused { updateDraft() }
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused { updateDraft() }
                }
        } label: {
            label
        }
    }

    private func updateDraft() {
        draft = format.format(value * scale)
    }
}

struct StepsRow<Label: View>: View {
    @Binding var text: String
    let isInvalid: Bool
    let identifier: String
    @ViewBuilder let label: Label
    @FocusState private var isFocused: Bool

    var body: some View {
        OptionField(isFocused: $isFocused) {
            TextField(text: $text, prompt: Text(verbatim: "1m 10m")) { label }
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier(identifier)
                // Steps are digits with ASCII unit letters (1m 10m 1d).
                .hayakiNumeric()
                .autocorrectionDisabled()
                .foregroundStyle(isInvalid ? Color.red : Color.primary)
                .focused($isFocused)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.asciiCapable)
                #endif
        } label: {
            label
        }
    }
}

/// A label, its field and the field's unit, in a row that starts typing
/// wherever it is tapped, not only on the few digits in it.
private struct OptionField<Field: View, Label: View>: View {
    var unit: OptionUnit?
    var number = 0
    let isFocused: FocusState<Bool>.Binding
    @ViewBuilder let field: Field
    @ViewBuilder let label: Label
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let unitText = unit?.text(after: number)
        LabeledContent {
            HStack(spacing: unit == .percent ? 1 : 4) {
                field
                    // VoiceOver reads the unit with the label.
                    .accessibilityLabel { name in
                        name
                        unitText
                    }
                unitText?
                    .foregroundStyle(SemanticColor.secondaryInk)
                    .accessibilityHidden(true)
            }
            // At the end of the line, too, where large text puts it below the label.
            .frame(maxWidth: textSize.isAccessibilitySize ? .infinity : nil, alignment: .trailing)
        } label: {
            label
        }
        // The row's own height and margins, so that all of it takes the tap.
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture { isFocused.wrappedValue = true }
        .listRowInsets(.vertical, 0)
    }
}
