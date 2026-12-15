import AnkiCore
import CollectionStore
import SwiftUI

/// The weekday the Statistics calendar starts on, for General settings. Saved
/// in the collection, where other Anki clients read it too.
public struct FirstWeekdayPicker: View {
    private let store: CollectionStore
    private let onError: (String) -> Void
    @State private var day: StatisticsWeekday?
    @Environment(\.locale) private var locale

    public init(store: CollectionStore, onError: @escaping (String) -> Void) {
        self.store = store
        self.onError = onError
    }

    public var body: some View {
        Picker(selection: Binding(get: { day ?? .sunday }, set: save)) {
            ForEach(StatisticsWeekday.allCases, id: \.self) { day in
                Text(verbatim: name(of: day)).tag(day)
            }
        } label: {
            Text("First Day of the Week", bundle: .module)
        }
        .disabled(day == nil)
        .accessibilityIdentifier("first-day-of-week")
        .task {
            do { day = try await StatisticsPreferences.load(from: store).firstWeekday }
            catch { report(error) }
        }
    }

    private func name(of day: StatisticsWeekday) -> String {
        var calendar = Calendar.statisticsCalendar
        calendar.locale = locale
        return calendar.weekdaySymbols[day.rawValue - 1]
    }

    private func save(_ chosen: StatisticsWeekday) {
        let previous = day
        day = chosen
        Task {
            do {
                day = try await StatisticsPreferences.save(.firstWeekday(chosen), in: store).firstWeekday
            } catch {
                day = previous
                report(error)
            }
        }
    }

    private func report(_ error: any Error) {
        onError((error as? CoreError)?.message ?? error.localizedDescription)
    }
}
