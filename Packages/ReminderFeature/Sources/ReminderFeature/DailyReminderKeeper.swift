import CollectionStore
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension View {
    /// Keeps the daily reminder's pending notifications current for as long
    /// as this view is shown. The app shell applies it to the open collection.
    ///
    /// The reminders are computed again after the collection changes, and
    /// whenever the app comes to the foreground or moves to the background;
    /// see `ReminderSchedule` for why. While `isStudying`, they wait until the
    /// session closes or the app moves to the background.
    public func keepingDailyReminderCurrent(
        store: CollectionStore,
        profileID: UUID? = nil,
        isStudying: @escaping @MainActor () -> Bool = { false }
    ) -> some View {
        modifier(DailyReminderKeeper(store: store, profileID: profileID, isStudying: isStudying))
    }
}

private struct DailyReminderKeeper: ViewModifier {
    let store: CollectionStore
    let profileID: UUID?
    let isStudying: @MainActor () -> Bool

    @Environment(\.scenePhase) private var scenePhase

    /// The deck list is read at the same moments and comes first: the
    /// reminders read every deck once for each day ahead.
    private static let deckListHeadStart = Duration.milliseconds(400)

    func body(content: Content) -> some View {
        content
            .task {
                try? await Task.sleep(for: Self.deckListHeadStart)
                guard !Task.isCancelled else { return }
                await schedule.keepCurrent(isStudying: isStudying)
            }
            .onChange(of: isStudying()) { _, studying in
                if !studying { updateAfterDeckList() }
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active where !isStudying():
                    updateAfterDeckList()
                case .background:
                    updateBeforeSuspension()
                default:
                    break
                }
            }
    }

    private var schedule: ReminderSchedule {
        ReminderSchedule(store: store, centre: SystemNotificationCentre(), profileID: profileID)
    }

    private func updateAfterDeckList() {
        Task {
            try? await Task.sleep(for: Self.deckListHeadStart)
            guard !isStudying() else { return }
            await schedule.update()
        }
    }

    /// Asks iOS for a little time before the app is suspended, so a change
    /// made just before leaving the app still reaches the reminders.
    private func updateBeforeSuspension() {
        #if canImport(UIKit)
        let application = UIApplication.shared
        let backgroundTask = application.beginBackgroundTask(withName: "Update the daily reminder")
        Task {
            await schedule.update()
            application.endBackgroundTask(backgroundTask)
        }
        #else
        Task { await schedule.update() }
        #endif
    }
}
