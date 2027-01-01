import CollectionStore
import HayakiAppearance
import SwiftUI

/// The Settings row that leads to sync. It shows the server when the learner
/// is signed in and "Off" when sync is not set up; it never prompts.
public struct SyncSettingsRow: View {
    @State private var model: SyncModel

    public init(store: CollectionStore) {
        _model = State(initialValue: SyncModel(store: store))
    }

    public init(model: SyncModel) {
        _model = State(initialValue: model)
    }

    public var body: some View {
        NavigationLink {
            SyncScreen(model: model)
        } label: {
            LabeledContent {
                if case .syncing = model.mediaStatus {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(Text("Syncing Media…", bundle: .module))
                } else if let account = model.account {
                    if let server = account.server {
                        Text(verbatim: server.host() ?? server.absoluteString)
                    } else {
                        Text("AnkiWeb", bundle: .module)
                    }
                } else {
                    Text("Off", bundle: .module)
                }
            } label: {
                Label {
                    Text("Sync", bundle: .module)
                } icon: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
            }
        }
        .accessibilityIdentifier("sync-settings")
    }
}

/// Choosing a sync destination, signing in, and syncing the collection and media.
public struct SyncScreen: View {
    @Bindable private var model: SyncModel
    @State private var confirmingDestinationChange = false
    @State private var confirmingFullSync = false
    @State private var confirmingMetered = false

    public init(model: SyncModel) {
        self.model = model
    }

    public var body: some View {
        Form {
            if let account = model.account, !model.isChangingDestination {
                SignedInSections(model: model, account: account)
            } else {
                SignInSections(model: model)
                if let failure = model.status.failure {
                    FailureSection(failure: failure)
                }
            }
            if model.isChangingDestination {
                Section {
                    Button {
                        model.cancelDestinationChange()
                    } label: {
                        Text("Keep Current Sign-In", bundle: .module)
                    }
                    .disabled(model.isBusy)
                }
            } else if model.account != nil {
                Section {
                    Button {
                        confirmingFullSync = true
                    } label: {
                        Text("Force Full Sync…", bundle: .module)
                    }
                    .disabled(!model.canForceFullSync)
                    Button {
                        confirmingDestinationChange = true
                    } label: {
                        Text("Change Sync Destination…", bundle: .module)
                    }
                    .disabled(model.isBusy)
                }
                SignOutSection(model: model)
            }
            if model.destination == .selfHosted {
                Section { SyncCertificateRow(model: model) }
            }
            SyncPolicySection(model: model)
        }
        .hayakiScrollBackground()
        .navigationTitle(Text("Sync", bundle: .module))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onDisappear { model.dismissMeteredConfirmation() }
        .onChange(of: model.needsMeteredConfirmation, initial: true) { _, needed in
            confirmingMetered = needed
        }
        .alert(Text("Sync on a Metered Connection?", bundle: .module), isPresented: $confirmingMetered) {
            Button {
                Task { await model.confirmMeteredSync(alwaysAllow: false) }
            } label: {
                Text("Sync Once", bundle: .module)
            }
            Button {
                Task { await model.confirmMeteredSync(alwaysAllow: true) }
            } label: {
                Text("Always Allow", bundle: .module)
            }
            Button(role: .cancel) {
                model.dismissMeteredConfirmation()
            } label: {
                Text("Cancel", bundle: .module)
            }
        } message: {
            Text("Syncing can use cellular data or count against this connection’s data limit.", bundle: .module)
        }
        .alert(Text("Change Sync Destination?", bundle: .module), isPresented: $confirmingDestinationChange) {
            Button {
                model.beginDestinationChange()
            } label: {
                Text("Continue", bundle: .module)
            }
            Button(role: .cancel) {} label: {
                Text("Cancel", bundle: .module)
            }
        } message: {
            Text("Your current sign-in will stay active until you sign in to the new destination.", bundle: .module)
        }
        .alert(Text("Force Full Sync?", bundle: .module), isPresented: $confirmingFullSync) {
            Button {
                Task { await model.forceFullSync() }
            } label: {
                Text("Force Full Sync", bundle: .module)
            }
            Button(role: .cancel) {} label: {
                Text("Cancel", bundle: .module)
            }
        } message: {
            Text("The next sync will ask whether to upload or download the collection.", bundle: .module)
        }
    }
}

private struct SignInSections: View {
    @Bindable var model: SyncModel

    private var userNameLabel: Text {
        model.destination == .ankiWeb
            ? Text("Email Address", bundle: .module)
            : Text("User Name", bundle: .module)
    }

    var body: some View {
        Section {
            Picker(selection: Binding(
                get: { model.destination },
                set: { model.selectDestination($0) }
            )) {
                Text("AnkiWeb", bundle: .module).tag(SyncModel.Destination.ankiWeb)
                Text("Self-Hosted", bundle: .module).tag(SyncModel.Destination.selfHosted)
            } label: {
                Text("Sync Destination", bundle: .module)
            }
            .accessibilityIdentifier("sync-destination")
            if model.destination == .selfHosted {
                FieldRow {
                    Text("Server Address", bundle: .module)
                } field: {
                    TextField(text: $model.serverAddress, prompt: Text(verbatim: "https://sync.example.org/")) {
                        Text("Server Address", bundle: .module)
                    }
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                    .urlEntry()
                    .accessibilityIdentifier("server-address")
                }
            }
            FieldRow {
                userNameLabel
            } field: {
                TextField(text: $model.userName, prompt: Text("Required", bundle: .module)) {
                    userNameLabel
                }
                .textContentType(.username)
                .autocorrectionDisabled()
                .syncUserNameEntry(isEmail: model.destination == .ankiWeb)
                .accessibilityIdentifier("user-name")
            }
            FieldRow {
                Text("Password", bundle: .module)
            } field: {
                SecureField(text: $model.password, prompt: Text("Required", bundle: .module)) {
                    Text("Password", bundle: .module)
                }
                .textContentType(.password)
                .accessibilityIdentifier("password")
            }
        } footer: {
            Text("Hayaki stores the sign-in key in this device’s Keychain.", bundle: .module)
        }
        .disabled(model.isBusy)

        Section {
            if model.status == .signingIn {
                BusyRow(model: model) {
                    Text("Signing In…", bundle: .module)
                }
            } else {
                // A full-width filled button, so it reads as a button even
                // while disabled rather than as an empty text field.
                Button {
                    Task { await model.signIn() }
                } label: {
                    Text("Sign In", bundle: .module)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .hayakiProminentLabel()
                .controlSize(.large)
                .disabled(!model.canSignIn)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("sign-in")
            }
        }
    }
}

/// A form row with its label visible beside the field, which a field in a
/// form does not show by itself. The label stays readable at large text
/// sizes by stacking above the field.
private struct FieldRow<Label: View, Field: View>: View {
    @ViewBuilder let label: Label
    @ViewBuilder let field: Field

    // VoiceOver reads the field's own title, so the visible label is hidden from it.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                label
                    .fixedSize()
                    .accessibilityHidden(true)
                field
                    .multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: 4) {
                label
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                field
            }
        }
    }
}

private struct SignedInSections: View {
    let model: SyncModel
    let account: SyncAccount

    var body: some View {
        Section {
            LabeledContent {
                if let server = account.server {
                    Text(verbatim: server.absoluteString)
                } else {
                    Text("AnkiWeb", bundle: .module)
                }
            } label: {
                Text("Sync Destination", bundle: .module)
            }
            LabeledContent {
                Text(verbatim: account.userName)
            } label: {
                if account.server == nil {
                    Text("Email Address", bundle: .module)
                } else {
                    Text("User Name", bundle: .module)
                }
            }
        } header: {
            if account.server == nil {
                Text("Account", bundle: .module, comment: "Header of the signed-in section on the Sync screen when using AnkiWeb.")
            } else {
                Text("Your Sync Server", bundle: .module, comment: "Header of the signed-in section on the Sync screen when using a self-hosted sync server.")
            }
        }

        SyncStatusSection(model: model)

        Section {
            if model.isTransferring {
                Button(role: .cancel) {
                    model.cancel()
                } label: {
                    Text("Cancel Sync", bundle: .module)
                }
                .accessibilityIdentifier("cancel-sync")
            } else {
                Button {
                    Task { await model.sync() }
                } label: {
                    Label {
                        Text("Sync Now", bundle: .module)
                    } icon: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(!model.canStartManualSync)
            }
        } footer: {
            Text("Syncing sends the changes made on this device to the server and brings in the changes made on your other devices.", bundle: .module)
        }
    }
}

/// The collection and media status rows, each followed by its failure and a
/// Retry row when it failed.
private struct SyncStatusSection: View {
    let model: SyncModel
    @Environment(\.locale) private var locale

    private var message: String? {
        SyncStatusRow.collectionMessage(
            for: model.status,
            backedUpBeforeDownload: model.backedUpBeforeDownload,
            backupFolderName: model.backupFolderName,
            locale: locale
        )
    }

    var body: some View {
        let collection = SyncStatusRow(collection: model.status, lastSynced: model.lastCollectionSync)
        let media = SyncStatusRow(media: model.mediaStatus, lastSynced: model.lastMediaSync)
        Section {
            StatusRowView(row: collection, message: message) {
                Text("Collection", bundle: .module)
            }
            .accessibilityIdentifier("collection-sync-status")
            if let failure = collection.failure {
                FailureRow(failure: failure)
                Button {
                    Task { await model.sync() }
                } label: {
                    Text("Retry", bundle: .module)
                }
                .disabled(!model.canStartManualSync)
                .accessibilityIdentifier("retry-sync")
            }
            if case .choosingDirection(let choice) = model.status {
                DirectionChoice(model: model, choice: choice)
            }
            if model.status == .fullSyncRequested {
                Text("A full sync will run next time you sync.", bundle: .module)
                    .foregroundStyle(.secondary)
            }

            StatusRowView(row: media, mediaTiming: model.mediaTiming) {
                Text("Media", bundle: .module)
            }
            .accessibilityIdentifier("media-sync-status")
            if let failure = media.failure {
                FailureRow(failure: failure)
            }
            if model.canRetryMediaSync {
                Button {
                    Task { await model.retryMediaSync() }
                } label: {
                    if model.hasResumableMedia {
                        Text("Resume Media Sync", bundle: .module)
                    } else {
                        Text("Retry Media Sync", bundle: .module)
                    }
                }
                .accessibilityIdentifier("retry-media-sync")
            }
        } header: {
            Text("Status", bundle: .module)
        }
    }
}

/// One labeled status row: icon, title and status, the last sync time, and
/// a progress bar with the core's counts while it runs.
private struct StatusRowView<Title: View>: View {
    let row: SyncStatusRow
    var message: String?
    var mediaTiming: MediaSyncTiming?
    @ViewBuilder let title: Title
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    heading
                    Spacer(minLength: 12)
                    statusText
                }
                VStack(alignment: .leading, spacing: 2) {
                    heading
                    statusText
                }
            }
            if row.isRunning {
                ProgressView(value: row.fraction)
                    .progressViewStyle(.linear)
                if let detail = row.progressDetail {
                    Text(verbatim: detail)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if let mediaTiming {
                    mediaActivity(mediaTiming)
                }
            } else if let lastSynced = row.lastSynced {
                // Redrawn each minute so "2 minutes ago" stays true.
                TimelineView(.everyMinute) { _ in
                    Text("Last synced \(lastSynced.formatted(.relative(presentation: .named)))", bundle: .module)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            if let message {
                Text(verbatim: message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func mediaActivity(_ timing: MediaSyncTiming) -> some View {
        TimelineView(.periodic(from: timing.startedAt, by: 5)) { context in
            let elapsed = elapsedTime(since: timing.startedAt, at: context.date)
            Text("Elapsed: \(elapsed)", bundle: .module)
            if let lastProgress = timing.lastProgressAt {
                let age = elapsedTime(since: lastProgress, at: context.date)
                Text("Last progress: \(age) ago", bundle: .module)
            }
        }
        .font(.footnote.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func elapsedTime(since start: Date, at end: Date) -> String {
        Duration.seconds(max(0, end.timeIntervalSince(start))).formatted(.time(pattern: .hourMinuteSecond))
    }

    private var heading: some View {
        Label {
            title
        } icon: {
            Image(systemName: row.systemImage)
                .foregroundStyle(iconStyle)
                .symbolEffect(.rotate, isActive: row.isRunning && !reduceMotion)
                .accessibilityHidden(true)
        }
    }

    private var statusText: some View {
        Text(row.status)
            .foregroundStyle(.secondary)
    }

    /// Only a problem gets a colour. Synced is a neutral check (green means
    /// Due), and the accent never marks a status.
    private var iconStyle: Color {
        switch row.kind {
        case .failed, .oneWay: .orange
        case .synced, .syncing, .notSynced, .cancelled, .interrupted: .secondary
        }
    }
}

/// The reason a sync failed, in the row under its status row.
private struct FailureRow: View {
    let failure: SyncFailure

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: failure.message)
            if let detail = failure.detail {
                Text(verbatim: detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Asks which side to keep. Nothing is overwritten until a button is chosen.
private struct DirectionChoice: View {
    let model: SyncModel
    let choice: FullSyncChoice

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Choose Which Collection to Keep", bundle: .module)
                .font(.headline)
            Group {
                switch choice {
                case .either:
                    Text("A one-way sync replaces one collection with the other. Choose which collection to keep.", bundle: .module)
                case .uploadOnly:
                    Text("The server has no collection yet. Nothing has been changed yet.", bundle: .module)
                case .downloadOnly:
                    Text("The collection on this device is empty. Nothing has been changed yet.", bundle: .module)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)

        if choice.allowsUpload {
            ChoiceButton(systemImage: "arrow.up.circle") {
                Text("Upload to Server", bundle: .module)
            } explanation: {
                if choice == .uploadOnly {
                    Text("Send the collection on this device to the server, so your other devices can download it.", bundle: .module)
                } else {
                    Text("Replace the collection on the server with the one on this device. Changes that only the server has, from your other devices, are lost.", bundle: .module)
                }
            } action: {
                Task { await model.upload() }
            }
        }
        if choice.allowsDownload {
            ChoiceButton(systemImage: "arrow.down.circle") {
                Text("Download from Server", bundle: .module)
            } explanation: {
                if choice == .downloadOnly {
                    Text("Replace the empty collection on this device with the one on the server.", bundle: .module)
                } else {
                    Text("Replace the collection on this device with the one on the server. Changes that only this device has are lost. The collection on this device is backed up first.", bundle: .module)
                }
            } action: {
                Task { await model.download() }
            }
        }
        Button {
            model.keepBoth()
        } label: {
            Text("Not Now", bundle: .module)
        }
    }
}

private struct ChoiceButton<Title: View, Explanation: View>: View {
    let systemImage: String
    @ViewBuilder let title: Title
    @ViewBuilder let explanation: Explanation
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    title
                    explanation
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: systemImage)
            }
        }
    }
}

/// What is under way, with a button to cancel it.
private struct BusyRow<Description: View>: View {
    let model: SyncModel
    @ViewBuilder let description: Description

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            description
            Button(role: .cancel) {
                model.cancel()
            } label: {
                Text("Cancel", bundle: .module)
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }
}

private struct FailureSection: View {
    let failure: SyncFailure

    var body: some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: failure.message)
                    if let detail = failure.detail {
                        Text(verbatim: detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: failure.reason == .cancelled ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(failure.reason == .cancelled ? Color.secondary : Color.orange)
            }
        }
    }
}

private struct SignOutSection: View {
    let model: SyncModel

    var body: some View {
        Section {
            Button(role: .destructive) {
                model.signOut()
            } label: {
                Text("Sign Out", bundle: .module)
            }
            .disabled(model.isBusy)
        } footer: {
            Text("Signing out removes the server's key from this device. Your collection stays on this device.", bundle: .module)
        }
    }
}

private extension View {
    /// The packages also build for macOS, where tests run; these keyboard
    /// settings exist on iOS only.
    @ViewBuilder
    func urlEntry() -> some View {
        #if os(iOS)
        keyboardType(.URL).textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    @ViewBuilder
    func syncUserNameEntry(isEmail: Bool) -> some View {
        #if os(iOS)
        keyboardType(isEmail ? .emailAddress : .default).textInputAutocapitalization(.never)
        #else
        self
        #endif
    }
}
