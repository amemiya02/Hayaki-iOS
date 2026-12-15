import CollectionStore
import HayakiAppearance
import NoteEditorFeature
import PackagesFeature
import ReminderFeature
import StudyFeature
import SwiftUI
import SyncFeature

/// How the More section appears in the tab bar and sidebar.
public enum SettingsSection {
    public static var title: Text { Text("More", bundle: .module) }
    /// The plain symbol: the tab bar draws symbols in their fill variant, which
    /// would turn `ellipsis.circle` into a heavy filled circle.
    public static let systemImage = "ellipsis"
}

/// The More section: a search field, the account card, then one row per area
/// in four groups (Study, Collection, App and Help).
public struct SettingsScreen<ProfileEntry: View>: View {
    private let store: CollectionStore
    private let sync: SyncModel
    private let backups: BackupModel
    private let profileID: UUID
    private let profileName: String
    private let profileEntry: ProfileEntry
    @State private var query = ""
    @Environment(\.hayakiTheme) private var theme

    /// - Parameter profileEntry: The row that leads to Profiles, shown with
    ///   the Sync row behind the account card.
    public init(
        store: CollectionStore,
        sync: SyncModel,
        backups: BackupModel,
        profileID: UUID,
        profileName: String,
        @ViewBuilder profileEntry: () -> ProfileEntry
    ) {
        self.store = store
        self.sync = sync
        self.backups = backups
        self.profileID = profileID
        self.profileName = profileName
        self.profileEntry = profileEntry()
    }

    public var body: some View {
        NavigationStack {
            let groups = SettingsGroup.matching(query, locale: Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en"))
            List {
                ForEach(groups, id: \.group) { group, topics in
                    Section {
                        if group == .account {
                            AccountCard(model: sync, profileName: profileName) {
                                AccountScreen(sync: sync, profileEntry: profileEntry)
                            }
                        } else {
                            ForEach(topics, id: \.self, content: row)
                        }
                    } header: {
                        group.title
                            .foregroundStyle(SemanticColor.secondaryInk)
                    }
                }
            }
            .hayakiScrollBackground()
            .overlay {
                if groups.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle(SettingsSection.title)
            #if os(iOS)
            .searchable(
                text: $query, placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text("Search Settings", bundle: .module)
            )
            #else
            .searchable(text: $query, prompt: Text("Search Settings", bundle: .module))
            #endif
        }
        // Import and Export are menus, and a menu's item cannot present a sheet.
        .packageSheets(store: store)
    }

    @ViewBuilder
    private func row(_ topic: SettingsTopic) -> some View {
        switch topic {
        case .profiles, .sync:
            // Behind the account card.
            EmptyView()
        case .reviewer:
            link("Reviewer", icon: .reviewer) { ReviewerSettingsScreen(store: store) }
        case .reminders:
            NavigationLink {
                RemindersScreen(store: store, profileID: profileID)
            } label: {
                LabeledContent {
                    DailyReminderSummary()
                } label: {
                    label("Reminders", icon: .reminders)
                }
            }
            .settingsIcon(.reminders)
        case .noteTypes:
            link("Note Types", icon: .noteTypes) { NoteTypesScreen(store: store) }
        case .importing:
            menu("Import", icon: .importing) {
                ImportPackageButton()
                TextImportButton()
            }
        case .exporting:
            menu("Export", icon: .exporting) {
                ExportPackageButton(store: store)
                TextExportButton(store: store)
            }
        case .backups:
            link("Backups", icon: .backups) { BackupsScreen(model: backups, sync: sync) }
        case .storage:
            link("Manage Space", icon: .storage) { CollectionMaintenanceScreen(store: store, sync: sync) }
        case .transfer:
            link("Transfer Guide", icon: .transfer) { TransferGuideScreen(store: store, sync: sync) }
        case .appearance:
            link("Appearance", value: theme.theme.title, icon: .appearance) {
                AppearanceSettingsScreen(background: DeckBackground(collectionFolder: store.location.folder))
            }
        case .accessibility:
            link("Accessibility", icon: .accessibility) { AccessibilitySettingsScreen(store: store) }
        case .general:
            link("General", icon: .general) { GeneralSettingsScreen(store: store) }
        case .advanced:
            link("Advanced", icon: .advanced) { AdvancedSettingsScreen() }
        case .help:
            link("Help", icon: .help) { HelpScreen() }
        case .about:
            link("About", value: Text(verbatim: AboutScreen.appVersion), icon: .about) { AboutScreen() }
        #if DEBUG
        case .developer:
            link("Developer Options", icon: .developer) { DeveloperSettingsScreen() }
        #endif
        }
    }

    private func link<Content: View>(
        _ title: LocalizedStringKey, value: Text? = nil, icon: SettingsIcon, @ViewBuilder destination: () -> Content
    ) -> some View {
        NavigationLink(destination: destination) {
            LabeledContent {
                value
            } label: {
                label(title, icon: icon)
            }
        }
        .settingsIcon(icon)
    }

    private func menu<Content: View>(
        _ title: LocalizedStringKey, icon: SettingsIcon, @ViewBuilder content: () -> Content
    ) -> some View {
        Menu(content: content) {
            HStack {
                label(title, icon: icon)
                    .labelStyle(SettingsIconLabelStyle(icon: icon))
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        // A row like the others, not an accent-coloured button.
        .foregroundStyle(.primary)
        .accessibilityIdentifier(icon == .importing ? "more-import" : "more-export")
    }

    private func label(_ title: LocalizedStringKey, icon: SettingsIcon) -> some View {
        Label {
            Text(title, bundle: .module)
        } icon: {
            Image(systemName: icon.symbol)
        }
    }
}

extension SettingsGroup {
    /// The account card needs no header.
    fileprivate var title: Text? {
        switch self {
        case .account: nil
        case .study: Text("Study", bundle: .module, comment: "More: the group with Reviewer, Reminders and Note Types.")
        case .collection: Text("Collection", bundle: .module, comment: "More: the group with Import, Export and Backups.")
        case .app: Text("App", bundle: .module, comment: "More: the group with Appearance, General and Advanced.")
        case .help: Text("Help", bundle: .module)
        }
    }
}

/// Behind the account card: the profiles, and how the open one syncs.
private struct AccountScreen<ProfileEntry: View>: View {
    let sync: SyncModel
    let profileEntry: ProfileEntry

    var body: some View {
        List {
            Section { profileEntry.settingsIcon(.profiles) }
            Section { SyncSettingsRow(model: sync).settingsIcon(.sync) }
        }
        .hayakiScrollBackground()
        .navigationTitle(Text("Profiles and Sync", bundle: .module))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

/// The daily reminder, and the decks that remind on their own.
private struct RemindersScreen: View {
    let store: CollectionStore
    let profileID: UUID

    var body: some View {
        List {
            ReminderSettingsRow(store: store, profileID: profileID)
            DeckReminderSettingsRow(store: store, profileID: profileID)
        }
        .labelStyle(.titleOnly)
        .hayakiScrollBackground()
        .navigationTitle(Text("Reminders", bundle: .module))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
