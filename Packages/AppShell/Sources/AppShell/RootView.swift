import CollectionStore
import ExtensionBridge
import HayakiAppearance
import NoteEditorFeature
import PackagesFeature
import ReminderFeature
import SwiftUI
import SyncFeature
import UniformTypeIdentifiers

/// The whole app: a short opening state while the collection opens, then the
/// sections.
public struct RootView: View {
    private let model: AppModel
    private var appearance = AppearanceSettings()
    @State private var choosingRecoveryPackage = false
    @State private var recoveryPackage: URL?
    @State private var recoveryPickerError: String?

    // All app windows use the same active profile and set of operations.
    private static let launchModel: AppModel = {
        #if DEBUG
        if let testModel = UITestLaunch.model { return testModel }
        #endif
        return AppModel(extensionBridge: .appGroup, reminderCentre: SystemNotificationCentre())
    }()

    public init() {
        model = Self.launchModel
    }

    /// Work that must be done before the app finishes launching. The app
    /// calls it from its initializer.
    public static func prepareForLaunch() {
        // Opening a reminder that launched the app is only noticed if the
        // notification delegate is in place by then.
        ReminderOpener.shared.install()
        #if DEBUG
        UITestLaunch.openQuickActionIfAsked()
        #endif
    }

    /// The app passes its aggregate phase so that one window never starts
    /// background sync while another window is still active.
    public static func handleAppPhase(_ phase: ScenePhase) {
        let model = launchModel
        guard let sync = model.sync, let backups = model.backups else { return }
        switch phase {
        case .active:
            Task { await foregroundSync(model, sync: sync) }
        case .background:
            guard sync.isBusy || model.collectionIsIdle else { return }
            #if os(iOS)
            let time = SyncBackgroundTime { sync.interruptTransfer() }
            guard time.isValid else { return }
            #endif
            Task {
                #if os(iOS)
                defer { time.end() }
                #endif
                #if os(iOS)
                guard time.isValid else { return }
                #endif
                // A sync the app was left during only has to finish.
                let wasSyncing = sync.isTransferring
                for await busy in Observations({ sync.isBusy }) where !busy { break }
                guard model.sync === sync, model.collectionIsIdle else { return }
                let hasSynced = if wasSyncing { true } else { await sync.automaticSync(.background) }
                if hasSynced, model.sync === sync {
                    await model.updateWidgetsAndReminders()
                }
                #if os(iOS)
                guard time.isValid else { return }
                #endif
                if model.sync === sync, model.collectionIsIdle {
                    await backups.createAutomaticBackup()
                }
            }
        default:
            break
        }
    }

    fileprivate static func foregroundSync(_ model: AppModel, sync: SyncModel) async {
        guard model.sync === sync, model.collectionIsIdle else { return }
        if await !sync.automaticSync(.foreground) {
            await sync.refreshBadge()
        }
    }

    public var body: some View {
        Group {
            switch model.state {
            case .opening:
                ProgressView {
                    Text("Opening Your Collection…", bundle: .module)
                }
            case .ready(let store):
                if let importer = model.packageImport, let textImport = model.textImport,
                   let sync = model.sync, let backups = model.backups {
                    ReadyView(store: store, model: model, packageImport: importer, textImport: textImport, sync: sync, backups: backups)
                        .id(model.activeProfile.id)
                        .disabled(model.isSwitchingProfile)
                        .overlay {
                            if model.isSwitchingProfile {
                                ProgressView {
                                    Text("Opening Your Collection…", bundle: .module)
                                }
                                .padding()
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                            }
                        }
                }
            case .failed(let message):
                OpeningFailureView(
                    model: model, message: message,
                    restore: { recoveryPackage = $0 }, choosePackage: { choosingRecoveryPackage = true }
                )
            }
        }
        .hayakiAppearance()
        .onChange(of: appearance.theme, initial: true) { _, theme in
            model.appExtensions?.publish(
                ExtensionAccent(lightRGB: theme.palette.lightAccentRGB, darkRGB: theme.palette.darkAccentRGB)
            )
        }
        .task {
            await model.open()
            await model.routeWaitingDeckLink()
        }
        .onChange(of: ReminderOpener.shared.deckListRequested, initial: true) { _, requested in
            guard requested else { return }
            ReminderOpener.shared.deckListRequested = false
            askToOpen(.decks(profileID: nil))
        }
        .onChange(of: ReminderOpener.shared.deckRequested, initial: true) { _, requested in
            guard let requested else { return }
            ReminderOpener.shared.deckRequested = nil
            if let deckID = requested.deckID {
                askToOpen(.deck(profileID: requested.profileID, deckID: deckID, action: .study))
            } else {
                askToOpen(.decks(profileID: requested.profileID))
            }
        }
        .onChange(of: model.canHandleExtensionWork) { _, ready in
            if ready { Task { await model.routeWaitingDeckLink() } }
        }
        .onChange(of: model.canRouteWaitingImport, initial: true) { _, ready in
            if ready { Task { await model.routeWaitingImport() } }
        }
        .fileImporter(isPresented: $choosingRecoveryPackage, allowedContentTypes: [.ankiCollectionPackage]) { result in
            switch result {
            case .success(let url): recoveryPackage = url
            case .failure(let error): recoveryPickerError = error.localizedDescription
            }
        }
        .alert(
            Text("Restore Collection?", bundle: .module),
            isPresented: Binding(get: { recoveryPackage != nil }, set: { if !$0 { recoveryPackage = nil } }),
            presenting: recoveryPackage
        ) { package in
            Button(role: .destructive) {
                Task { await model.recoverCollection(from: package) }
            } label: {
                Text("Restore", bundle: .module)
            }
            Button(role: .cancel) { recoveryPackage = nil } label: {
                Text("Cancel", bundle: .module)
            }
        } message: { package in
            Text("Restore “\(package.lastPathComponent)” to this device? The damaged database is copied to Backups first.", bundle: .module)
        }
        .alert(
            Text("Could Not Open Package", bundle: .module),
            isPresented: Binding(get: { recoveryPickerError != nil }, set: { if !$0 { recoveryPickerError = nil } })
        ) {
            Button { recoveryPickerError = nil } label: { Text("OK", bundle: .module) }
        } message: {
            Text(verbatim: recoveryPickerError ?? "")
        }
        // A collection package or deck package opened from Files, AirDrop or
        // another app's share sheet.
        .onOpenURL { url in
            if let link = DeckLink(url: url) {
                askToOpen(link)
            } else if url.isFileURL {
                Task { await model.openPackage(url) }
            }
        }
        .alert(
            Text("Could Not Open Package", bundle: .module),
            isPresented: Binding(get: { model.packageLinkError != nil }, set: { if !$0 { model.packageLinkError = nil } })
        ) {
            Button { model.packageLinkError = nil } label: { Text("OK", bundle: .module) }
        } message: {
            Text(verbatim: model.packageLinkError ?? "")
        }
        .alert(
            Text("Could Not Open Deck", bundle: .module),
            isPresented: Binding(get: { model.deckLinkError != nil }, set: { if !$0 { model.deckLinkError = nil } })
        ) {
            Button { model.deckLinkError = nil } label: { Text("OK", bundle: .module) }
        } message: {
            Text(verbatim: model.deckLinkError ?? "")
        }
    }

    private func askToOpen(_ link: DeckLink) {
        model.waitingDeckLink = AppModel.LinkRequest(link: link)
        Task { await model.routeWaitingDeckLink() }
    }
}

/// The ways out when the collection could not open: trying again, restoring a
/// backup of it, or going on with another profile.
private struct OpeningFailureView: View {
    let model: AppModel
    let message: String
    let restore: (URL) -> Void
    let choosePackage: () -> Void
    @State private var showsAllBackups = false

    var body: some View {
        let backups = showsAllBackups ? model.recoveryBackups[...] : model.recoveryBackups.prefix(5)
        let otherProfiles = model.profiles.filter { $0 != model.activeProfile }
        List {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(SemanticColor.secondaryInk)
                        .accessibilityHidden(true)
                    Text("Could Not Open Your Collection", bundle: .module)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if !otherProfiles.isEmpty {
                        Text(verbatim: model.activeProfile.name)
                            .font(.headline)
                    }
                    Text(verbatim: message)
                        .font(.subheadline)
                        .foregroundStyle(SemanticColor.secondaryInk)
                    Button {
                        Task { await model.retryOpening() }
                    } label: {
                        Text("Try Again", bundle: .module)
                            .fontWeight(.semibold)
                            .frame(minWidth: 160)
                    }
                    .buttonStyle(.glassProminent)
                    .hayakiProminentLabel()
                    .controlSize(.large)
                    .padding(.top, 12)
                    .accessibilityIdentifier("retry-opening")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .listRowBackground(Color.clear)
            }
            if model.canRecover {
                Section {
                    ForEach(backups) { backup in
                        Button {
                            restore(backup.url)
                        } label: {
                            Text(backup.date.formatted(date: .abbreviated, time: .shortened))
                        }
                    }
                    if backups.count < model.recoveryBackups.count {
                        Button { showsAllBackups = true } label: { Text("Show All Backups", bundle: .module) }
                    }
                    Button(action: choosePackage) { Text("Choose Recovery Package", bundle: .module) }
                } header: {
                    Text("Restore a Backup", bundle: .module)
                }
            }
            if !otherProfiles.isEmpty {
                Section {
                    ForEach(otherProfiles) { profile in
                        Button {
                            Task { await model.openProfile(profile.id) }
                        } label: {
                            Text(verbatim: profile.name)
                        }
                    }
                } header: {
                    Text("Open Another Profile", bundle: .module)
                }
            }
        }
        .hayakiScrollBackground()
    }
}

private struct ReadyView: View {
    let store: CollectionStore
    let model: AppModel
    let packageImport: PackageImportModel
    let textImport: TextImportModel
    let sync: SyncModel
    let backups: BackupModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        SectionsView(store: store, sync: sync, backups: backups, model: model)
        .keepingDailyReminderCurrent(
            store: store, profileID: model.activeProfile.id, isStudying: { model.isStudying }
        )
        .modifier(ExtensionIntegration(store: store, profile: model.activeProfile, model: model))
        .packageImport(packageImport)
        .textImport(textImport)
        .onChange(of: packageImport.step) { _, step in
            if case .finished = step { backups.loadBackups() }
        }
        .task(id: sync.network != nil) {
            guard scenePhase == .active, sync.network != nil else { return }
            if model.collectionIsIdle { await backups.createAutomaticBackup() }
            guard !Task.isCancelled else { return }
            await RootView.foregroundSync(model, sync: sync)
        }
        .task(id: sync.policy.showsStatusBadge) {
            guard sync.policy.showsStatusBadge else { return }
            for await change in store.changes() where change.contains(.mtime) {
                if scenePhase == .active, model.collectionIsIdle, !model.isStudying {
                    await sync.refreshBadge()
                }
            }
        }
        .onChange(of: model.isStudying) { wasStudying, nowStudying in
            if wasStudying && !nowStudying { refreshSyncBadge() }
        }
        .onChange(of: sync.account?.hostKey) { _, _ in refreshSyncBadge() }
        .onChange(of: sync.account?.server) { _, _ in refreshSyncBadge() }
        .onChange(of: sync.policy.showsStatusBadge) { _, _ in refreshSyncBadge() }
        .onChange(of: sync.network) { old, _ in
            guard old != nil else { return }
            if sync.hasResumableMedia, sync.policy.automatic {
                resumeMediaOnForeground()
            } else {
                refreshSyncBadge()
            }
        }
        .onChange(of: sync.mediaStatus == .interrupted) { _, interrupted in
            if interrupted, sync.policy.automatic { resumeMediaOnForeground() }
        }
    }

    private func resumeMediaOnForeground() {
        guard scenePhase == .active else { return }
        Task { await RootView.foregroundSync(model, sync: sync) }
    }

    private func refreshSyncBadge() {
        guard scenePhase == .active, model.collectionIsIdle else { return }
        Task { await sync.refreshBadge() }
    }
}
