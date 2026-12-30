import HayakiAppearance
import SwiftUI

/// How many reviews each weekday takes, Monday first: seven columns where
/// their words fit, else a row for each day.
struct EasyDaysRows: View {
    @Binding var values: [Float]
    @State private var columnsFit = true
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        if columnsFit {
            ViewThatFits(in: .horizontal) {
                // Clear of the section's round corners where the words are short.
                columns.padding(.horizontal, 10)
                columns
                Color.clear
                    .frame(height: 52)
                    .onAppear { columnsFit = false }
            }
            .listRowInsets(EdgeInsets(top: 12, leading: 4, bottom: 12, trailing: 4))
        } else {
            ForEach(0..<7, id: \.self) { day in
                Picker(selection: Binding { value(on: day) } set: { setValue($0, on: day) }) {
                    ForEach(EasyDay.allCases.reversed(), id: \.self) { choice in
                        choice.title.tag(choice.rawValue)
                    }
                } label: {
                    name(of: day)
                }
                // Try the columns again where there is more room for them.
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { old, new in
                    if new > old { columnsFit = true }
                }
                .onChange(of: textSize) { columnsFit = true }
            }
        }
    }

    private var columns: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { day in
                let choice = EasyDay(value(on: day))
                Button {
                    setValue(choice.next.rawValue, on: day)
                } label: {
                    VStack(spacing: 4) {
                        Text(verbatim: EasyDay.shortNames[day])
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ink(for: choice))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(fill(for: choice), in: .rect(cornerRadius: 10))
                        // Wide enough for each word, so a tap moves nothing.
                        ZStack {
                            ForEach(EasyDay.allCases, id: \.self) { word in
                                word.title.opacity(word == choice ? 1 : 0)
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(SemanticColor.secondaryInk)
                        .fixedSize()
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name(of: day))
                .accessibilityValue(choice.title)
            }
        }
    }

    private func name(of day: Int) -> Text {
        Text(verbatim: Calendar.current.weekdaySymbols[(day + 1) % 7])
    }

    private func fill(for choice: EasyDay) -> AnyShapeStyle {
        switch choice {
        case .normal: AnyShapeStyle(.fill.tertiary)
        case .reduced: AnyShapeStyle(theme.accentSoft)
        case .minimum: AnyShapeStyle(theme.accent)
        }
    }

    private func ink(for choice: EasyDay) -> Color {
        switch choice {
        case .normal: .primary
        case .reduced: theme.onAccentSoft
        case .minimum: theme.onAccent
        }
    }

    private func value(on day: Int) -> Float {
        values.indices.contains(day) ? values[day] : 1
    }

    private func setValue(_ value: Float, on day: Int) {
        // A preset that never had easy days holds no percentages.
        var week = values + repeatElement(1, count: max(7 - values.count, 0))
        week[day] = value
        values = week
    }
}

/// How much of a normal day's reviews a weekday takes, in the order a tap goes through them.
enum EasyDay: Float, CaseIterable {
    case normal = 1, reduced = 0.5, minimum = 0

    /// Monday first, as Anki stores the week.
    static var shortNames: [String] {
        let names = Calendar.current.shortWeekdaySymbols
        return Array(names[1...] + names[..<1])
    }

    /// Anki reads every value between the two ends as reduced.
    init(_ value: Float) {
        self = EasyDay(rawValue: value) ?? .reduced
    }

    var next: EasyDay {
        switch self {
        case .normal: .reduced
        case .reduced: .minimum
        case .minimum: .normal
        }
    }

    var title: Text {
        switch self {
        case .normal: Text("Normal", bundle: .module)
        case .reduced: Text("Reduced", bundle: .module)
        case .minimum: Text("Minimum", bundle: .module)
        }
    }
}
