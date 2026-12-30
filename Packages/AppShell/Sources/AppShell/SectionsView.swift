import BrowseFeature
import CollectionStore
import DeckOptionsFeature
import DecksFeature
import NoteEditorFeature
import PackagesFeature
import ReminderFeature
import SettingsFeature
import StatisticsFeature
import StudyFeature
import SwiftUI
import SyncFeature

/// The app's sections. iPhone shows them as tabs; iPad shows them in a
/// sidebar with the chosen section beside it.
///
/// Each section's screen comes from its feature package, which also supplies
/// its title and symbol; the shell only arranges them.
struct SectionsView: View {
    let store: CollectionStore
    let sync: SyncModel
    let backups: BackupModel
    @Bindable var model: AppModel
    @State private var selection: AppSection = .decks
    /// The deck list and today's summary. Kept here rather than in Decks so
    /// the Study action on every tab has it, and kept current on every tab.
    @State private var decks: DeckListModel
    /// Whether a study session covers this window, and its entry among those
    /// of all windows.
    @State private var isStudying = false
    @State private var session = OpenScreen()
    @State private var cover = StudyCover()
    @Environment(\.scenePhase) private var scenePhase

    init(store: CollectionStore, sync: SyncModel, backups: BackupModel, model: AppModel) {
        self.store = store
        self.sync = sync
        self.backups = backups
        self.model = model
        _decks = State(initialValue: DeckListModel(store: store))
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab(value: AppSection.decks) {
                DeckListScreen(
                    model: decks,
                    profileID: model.activeProfile.id,
                    presentation: Binding {
                        // The reviewer opens the options asked for during a session.
                        cover.isInPlace && model.deckPresentation?.showsOptions == true ? nil : model.deckPresentation
                    } set: {
                        model.deckPresentation = $0
                    },
                    onStudyingChange: { studying in
                        isStudying = studying
                        if studying { session.open(in: store.openStudySessions) }
                    }
                ) {
                    DeckSyncButton(model: sync)
                } welcome: { createDeck in
                    WelcomeScreen(store: store, sync: sync, createDeck: createDeck)
                }
                .syncProgressInset()
            } label: {
                Label { DecksSection.title } icon: { Image(systemName: DecksSection.systemImage) }
            }
            Tab(value: AppSection.browse) {
                BrowseScreen(store: store)
                    .syncProgressInset()
            } label: {
                Label { BrowseSection.title } icon: { Image(systemName: BrowseSection.systemImage) }
            }
            Tab(value: AppSection.statistics) {
                StatisticsScreen(store: store)
                    .syncProgressInset()
            } label: {
                Label { Text("Stats", bundle: .module) } icon: { Image(systemName: StatisticsSection.systemImage) }
            }
            Tab(value: AppSection.more) {
                SettingsScreen(
                    store: store, sync: sync, backups: backups,
                    profileID: model.activeProfile.id, profileName: model.activeProfile.name
                ) {
                    NavigationLink {
                        ProfilesScreen(model: model)
                    } label: {
                        LabeledContent {
                            Text(verbatim: model.activeProfile.name)
                        } label: {
                            Label {
                                Text("Profiles", bundle: .module)
                            } icon: {
                                Image(systemName: "person.crop.circle")
                            }
                        }
                    }
                    .accessibilityIdentifier("profiles-settings")
                }
                .syncProgressInset()
            } label: {
                Label { SettingsSection.title } icon: { Image(systemName: SettingsSection.systemImage) }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .sidebarOnWideScreens()
        .minimizingTabBarOnScroll()
        // The accessory shows the sync strip while a sync runs, and the
        // Study action whenever cards are left (iPhone, iOS 26.1 and later).
        .syncProgressAccessory(sync, idleEnabled: decks.state == .loaded && decks.summary.remaining > 0) {
            StudyAccessory(model: decks, start: startFromStudyAction)
        }
        // The deck list follows the collection on every tab, so the Study
        // action stays current after studying, syncing, importing or
        // undoing. It waits while a session covers the screen and catches up
        // when it closes.
        .task(id: isStudying) {
            guard !isStudying else { return }
            await decks.run()
        }
        .onChange(of: scenePhase) { _, phase in
            // A new study day may have begun while the app was away.
            if phase == .active, !isStudying {
                Task { await decks.refresh() }
            }
        }
        // Whoever waits for the session to close may then present a screen.
        .onChange(of: cover.isInPlace) { _, isInPlace in
            guard !isInPlace else { return }
            cover.notice = nil
            session.close()
        }
        // Inside addNoteAction, so the quick action and App Shortcut open the
        // same editor as the + buttons and Command-N.
        .modifier(OutsideRequests(model: model, cover: cover))
        .addNoteAction(store: store)
        .reviewerDestination { route, study in
            ReviewerDestinationView(route: route, store: store, decks: decks, study: study)
        }
        .onChange(of: model.decksRequested, initial: true) { _, request in
            if request != nil { selection = .decks }
        }
        .modifier(ExtensionIntegration(store: store, profile: model.activeProfile, model: model))
        .environment(cover)
    }
}

extension SectionsView {
    /// The Study action opens its session from Decks, whatever tab it was
    /// tapped on.
    private func startFromStudyAction(_ request: DeckPresentation) {
        model.deckPresentation = request
        selection = .decks
    }
}

private extension View {
    /// The tab bar shrinks while content scrolls down, leaving the Study
    /// action inline beside it.
    @ViewBuilder
    func minimizingTabBarOnScroll() -> some View {
        #if os(iOS)
        tabBarMinimizeBehavior(.onScrollDown)
        #else
        self
        #endif
    }

    /// On iPad, open with the sidebar showing rather than the tab bar. (The
    /// packages also build for macOS so their tests run on the Mac, where
    /// this does not apply.)
    @ViewBuilder
    func sidebarOnWideScreens() -> some View {
        #if os(iOS)
        defaultAdaptableTabBarPlacement(.sidebar)
        #else
        self
        #endif
    }
}

enum AppSection: Hashable {
    case decks
    case browse
    case statistics
    case more
}
