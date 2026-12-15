import HayakiAppearance
import SwiftUI

/// The top of More: whose collection this is, where it syncs, when it last
/// did, and a button that syncs it now. The rest of the card leads to
/// `destination`.
public struct AccountCard<Destination: View>: View {
    private let model: SyncModel
    private let profileName: String
    private let destination: Destination
    @State private var showsSync = false
    @ScaledMetric(relativeTo: .headline) private var avatarSize = 44.0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(model: SyncModel, profileName: String, @ViewBuilder destination: () -> Destination) {
        self.model = model
        self.profileName = profileName
        self.destination = destination()
    }

    public var body: some View {
        NavigationLink {
            destination
        } label: {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Image(systemName: "person.fill")
                    .font(.title3)
                    .foregroundStyle(SemanticColor.secondaryInk)
                    .frame(width: avatarSize, height: avatarSize)
                    .background(.fill.tertiary, in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: profileName)
                        .font(.headline)
                        .lineLimit(1)
                    Group {
                        account
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if model.hasAccount {
                            // Keeps "2 minutes ago" true while the screen stays open.
                            TimelineView(.everyMinute) { _ in
                                Text(verbatim: AccountCardStatus(model).text())
                            }
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(SemanticColor.secondaryInk)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if model.hasAccount {
                    syncButton
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("account-card")
        .sheet(isPresented: $showsSync, onDismiss: model.dismissMeteredConfirmation) {
            SyncSheet(model: model)
        }
    }

    private var account: Text {
        guard let account = model.account else {
            return Text("Not signed in", bundle: .module, comment: "More, account card: sync is not set up.")
        }
        return if let server = account.server {
            Text(verbatim: server.host() ?? server.absoluteString)
        } else {
            Text(verbatim: "AnkiWeb · \(account.userName)")
        }
    }

    private var syncButton: some View {
        Button(action: sync) {
            Text("Sync", bundle: .module)
                .fontWeight(.semibold)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .hayakiProminentLabel()
        .disabled(model.isBusy)
        .accessibilityIdentifier("account-sync")
    }

    /// Syncs here, and opens the Sync screen only when it has something to
    /// ask or to explain.
    private func sync() {
        Task {
            if model.canStartManualSync { await model.sync() }
            showsSync = model.needsAttention
        }
    }
}

extension SyncModel {
    /// Whether the sync waits for the learner, or failed for a reason to read.
    var needsAttention: Bool {
        if needsMeteredConfirmation { return true }
        return switch status {
        case .choosingDirection, .fullSyncRequested: true
        case .failed(let failure): failure.reason != .cancelled
        case .idle, .signingIn, .syncing, .synced: false
        }
    }
}

/// The last line of the account card.
struct AccountCardStatus {
    let row: SyncStatusRow
    let isTransferring: Bool

    @MainActor
    init(_ model: SyncModel) {
        self.init(
            row: SyncStatusRow(collection: model.status, lastSynced: model.lastCollectionSync),
            isTransferring: model.isTransferring
        )
    }

    init(row: SyncStatusRow, isTransferring: Bool) {
        self.row = row
        self.isTransferring = isTransferring
    }

    func text(now: Date = .now, bundle: Bundle = .module, locale: Locale = .current) -> String {
        if isTransferring {
            return String(localized: "Syncing…", bundle: bundle, locale: locale)
        }
        // A failure or a choice to make matters more than when it last worked.
        guard row.kind == .synced, let date = row.lastSynced else { return row.status }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .short
        // Never "in 0 seconds": the sync just finished.
        let time = formatter.localizedString(for: min(date, now.addingTimeInterval(-1)), relativeTo: now)
        return String(
            localized: "Synced \(time)", bundle: bundle, locale: locale,
            comment: "More, account card: when the collection last synced, as in \"Synced 2 min. ago\"."
        )
    }
}
