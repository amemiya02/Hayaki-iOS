import CollectionStore
import HayakiAppearance
import PackagesFeature
import SettingsFeature
import SwiftUI
import SyncFeature

/// What Decks shows while the collection has no decks, on first launch and
/// whenever the last deck goes: bring a collection, or start a new one. A
/// deck list takes its place as soon as there is a deck.
struct WelcomeScreen: View {
    let store: CollectionStore
    let sync: SyncModel
    let createDeck: () -> Void
    @State private var showsSync = false
    @Environment(\.importPackage) private var importPackage
    @Environment(\.showPackageSheet) private var showPackageSheet
    @Environment(\.hayakiTheme) private var theme
    @ScaledMetric(relativeTo: .title) private var iconSize = 88.0

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                header
                syncButton
                otherWays
                footer
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("welcome")
        .sheet(isPresented: $showsSync, onDismiss: sync.dismissMeteredConfirmation) {
            WelcomeSyncSheet(sync: sync)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image("WelcomeIcon", bundle: .module)
                .resizable()
                .scaledToFit()
                .frame(width: min(iconSize, 132), height: min(iconSize, 132))
                .clipShape(.rect(cornerRadius: min(iconSize, 132) * 0.225, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                .accessibilityHidden(true)
                .padding(.bottom, 12)
            Text("Welcome to Hayaki", bundle: .module)
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Bring your Anki collection, or start a new one.", bundle: .module)
                .foregroundStyle(SemanticColor.secondaryInk)
        }
        .multilineTextAlignment(.center)
    }

    private var syncButton: some View {
        Button {
            openSync(to: .ankiWeb)
        } label: {
            Label {
                // With an account, which may be on the learner's own server,
                // the collection there turned out to be empty too.
                if sync.hasAccount {
                    Text("Sync", bundle: .module)
                } else {
                    Text("Sync with AnkiWeb", bundle: .module)
                }
            } icon: {
                Image(systemName: "arrow.triangle.2.circlepath")
            }
            .fontWeight(.semibold)
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.glassProminent)
        .hayakiProminentLabel()
        .controlSize(.large)
        .accessibilityIdentifier("welcome-sync")
    }

    private var otherWays: some View {
        VStack(spacing: 0) {
            WelcomeRow(
                title: Text("Import a file", bundle: .module),
                detail: Text(".colpkg replaces your collection, .apkg adds Decks", bundle: .module),
                systemImage: "square.and.arrow.down"
            ) {
                importPackage?()
            }
            .accessibilityIdentifier("welcome-import")
            Divider().padding(.leading, 56)
            WelcomeRow(
                title: Text("Get Shared Decks", bundle: .module),
                detail: Text("Browse Decks others have shared on AnkiWeb", bundle: .module),
                systemImage: "globe"
            ) {
                showPackageSheet?(.sharedDecks)
            }
            .accessibilityIdentifier("shared-decks")
            Divider().padding(.leading, 56)
            WelcomeRow(
                title: Text("Create a Deck", bundle: .module),
                detail: Text("Start empty and add your own Notes", bundle: .module),
                systemImage: "rectangle.stack.badge.plus",
                action: createDeck
            )
            .accessibilityIdentifier("welcome-create-deck")
        }
        .background(theme.surface)
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
    }

    private var footer: some View {
        VStack(spacing: 0) {
            NavigationLink {
                TransferGuideScreen(store: store, sync: sync)
            } label: {
                Text("Transfer with a file", bundle: .module)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .accessibilityIdentifier("welcome-transfer")
            if !sync.hasAccount {
                Button {
                    openSync(to: .selfHosted)
                } label: {
                    Text("Use a self-hosted sync server", bundle: .module)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityIdentifier("welcome-self-hosted")
            }
        }
        .buttonStyle(.borderless)
        .font(.subheadline)
        // The accent alone never marks a control: in dark mode it reads like ink.
        .fontWeight(.semibold)
        .multilineTextAlignment(.center)
    }

    private func openSync(to destination: SyncModel.Destination) {
        // Keeps a sign-in there already is.
        sync.selectDestination(destination)
        showsSync = true
    }
}

/// One way to start, as a settings row with an explanation: icon, title,
/// detail and a chevron.
private struct WelcomeRow: View {
    let title: Text
    let detail: Text
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(SemanticColor.secondaryInk)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title
                    detail
                        .font(.subheadline)
                        .foregroundStyle(SemanticColor.secondaryInk)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .buttonStyle(WelcomeRowButtonStyle())
        .accessibilityElement(children: .combine)
    }
}

/// Darkens the whole row while it is pressed, as a list row does.
private struct WelcomeRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear))
            .contentShape(.rect)
    }
}

/// Signing in from the welcome, which then goes on by itself: it syncs and,
/// as this collection is empty, downloads the one on the server.
private struct WelcomeSyncSheet: View {
    let sync: SyncModel
    /// Syncing starts by itself once. After that the learner decides, so
    /// keeping both collections does not ask again at once.
    @State private var started = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SyncSheet(model: sync)
            .onAppear(perform: start)
            .onChange(of: sync.account?.hostKey) { _, _ in start() }
            .onChange(of: sync.status) { _, status in
                guard started else { return }
                switch status {
                case .choosingDirection(.downloadOnly): Task { await sync.download() }
                case .synced: dismiss()
                default: break
                }
            }
    }

    private func start() {
        guard !started else { return }
        if sync.status == .choosingDirection(.downloadOnly) {
            // The core says only the server has a collection: nothing here
            // can be lost, so there is nothing to ask.
            started = true
            Task { await sync.download() }
        } else if sync.canStartManualSync {
            started = true
            Task { await sync.sync() }
        }
    }
}
