# Feature packages

Nearly all of Hayaki's code lives in local Swift packages under `Packages/`. The app target (`App/HayakiApp.swift`) only shows `AppShell.RootView`.

```
Packages/
  AnkiCore/           Core Client (typed async calls into Anki's core)
  CollectionStore/    CollectionStore library, with SearchSyntax: what every field that takes an Anki search
                      does about curly quotes; CollectionTesting library for tests only
  HayakiAppearance/   Themes and tokens (HayakiTheme, hayakiBackground, hayakiScrollBackground, hayakiNumeric);
                      StatusViews: inlineErrorBanner(_:) with InlineErrorBanner, and loadingPlaceholder()
  AppShell/           AppModel (opens the collection at launch), RootView, SectionsView (tabs / sidebar),
                      WelcomeScreen; HayakiCommands (the app's menu commands: AddNoteCommands and
                      StudyCommands); AddNoteOpener (the Home Screen quick action and App Shortcut ask for
                      Add Note); OutsideRequests (shows in a window what was asked for from outside the
                      app: Add Note, a deck's options, an import)
  DecksFeature/       DeckListModel, DeckListScreen, DecksSection
  DeckOptionsFeature/ DeckOptionsModel (edits the core's own deck options messages in place), DeckOptionsScreen
                      (a searchable sheet with summary rows for less-used pages, opened from a deck's Options menu)
  BrowseFeature/      CardBrowserModel (search, rows fetched a page at a time, quick filters, selection,
                      undoable bulk actions), BrowseScreen, CardDetailModel, CardInfoScreen
  StatisticsFeature/  StatisticsModel and native views for today, card counts and ratings
  SettingsFeature/    SettingsScreen: one row per area
  PackagesFeature/    PackageImportModel, the import sheets (packageImport(_:)), ImportPackageButton;
                      PackageExportModel, PackageExportScreen (a sheet), ExportPackageButton
  NoteEditorFeature/  NoteEditorModel, NoteEditorScreen; addNoteAction(store:), which sets the shared
                      addNote action (and the focusedAddNote value for Command-N) and shows the editor
  StudyFeature/       StudySessionModel, StudyScreen (presented from Decks with studySession(of:store:)),
                      StudyCover (the session over a window: what the app asks the reviewer to open or say,
                      since nothing behind the session can show),
                      CardWebView and the card host page Resources/CardHost.html, served with the
                      media folder and the bundled MathJax (WebAssets/) through the
                      hayaki-card:// scheme (CardResources); CardAudioPlayer plays card audio;
                      AddNoteButton.swift: AddNoteAction (the addNote environment action and the
                      focusedAddNote focused value), AddNoteButton (the + button) and AddNoteCommands;
                      ReviewerShortcuts.swift: StudyCommands (the Study menu)
  SyncFeature/        SyncModel, SyncScreen and SyncSettingsRow (shown in Settings); SyncAccountStorage
                      (the Keychain); SyncAccessory and SyncAccessoryView: the sync strip
                      (syncProgressAccessory(_:) on the tab view, syncProgressInset() on each tab's
                      content for iOS 26.0); tests sync against a real sync server, see below
  ReminderFeature/    ReminderModel, ReminderScreen (the daily reminder); DeckReminderModel, DeckReminderScreen
                      (reminders of one deck); ReminderSchedule (plans the local notifications). Depends on
                      AnkiCore, CollectionStore and HayakiAppearance
  ExtensionBridge/    The App Group files the app and its extensions exchange (deck snapshot, shared notes),
                      and DeckLink, the links that widgets open
Extensions/           Share (the share sheet) and Widgets; they never open the collection
UITests/              UI tests of the assembled app (HayakiUITests target); see UITestLaunch in AppShell
```

## Where things go

A feature package is named `<Area>Feature` (module and folder alike), so its module never clashes with a SwiftUI type such as `Settings`. Inside it:

- `Sources/<Area>Feature/<Screen>Model.swift`: one `@MainActor @Observable` model per screen. Models depend only on `AnkiCore` and `CollectionStore`.
- `Sources/<Area>Feature/<Screen>Screen.swift` (and private subviews): SwiftUI views using stock components. A section's root screen has its own `NavigationStack`.
- `Sources/<Area>Feature/<Area>Section.swift` for a section shown in the tab bar and sidebar: its `title` and `systemImage`.
- `Sources/<Area>Feature/Resources/Localizable.xcstrings`: every user-visible string of the package, with a comment. In code: `Text("…", bundle: .module)` and `String(localized: "…", bundle: .module)`. The package declares `defaultLocalization: "en"` and `resources: [.process("Resources")]`.
- `Tests/<Area>FeatureTests/`: Swift Testing tests of the models, depending on `CollectionTesting`.

A new feature that is a new package (for example Study, presented from Decks) is added as a dependency of the package that presents it, and listed under `packages:` in `project.yml` so it shows in Xcode. A new section would also be added to `AppShell/Sources/AppShell/SectionsView.swift`; the four v1 sections already exist.

## The Core Client and the Collection Store

Screens are created with the open `CollectionStore` (`DeckListScreen(store:)`), which their model keeps.

- Reads go straight to the Core Client: `try await store.core.deckTree(…)`.
- Every call that modifies the collection goes through `try await store.modify(.someCall(request))`. It runs the call and then signals the change summary the core returned to every subscriber. The response type must conform to `CollectionChanging`; the common ones (`OpChanges`, `OpChangesWithCount`, `OpChangesWithId`, `OpChangesAfterUndo`, `OpChangesOnly`, `AddNoteResponse`, `AddNotesResponse`, `ImportResponse`) already do. Add a conformance for another response type in your own package.
- A model that shows collection data has a `run()` that the screen calls from `.task`: subscribe with `store.changes()` first, then load, then reload whenever a change intersects what the screen shows (see `DeckListModel.run()`). Subscribe inside `run()`, not in `init`: SwiftUI cancels and restarts `.task` when a screen disappears and reappears, and cancelling ends a stream.
- `store.undo()` undoes the last operation with the core's undo and returns its name.
- `store.replace { core, location in … }` closes the collection, lets the body overwrite it (a collection package import, a restore), reopens it and signals `.everything`.
- `store.reopening(after:)`, written `store.reopening { core in … }`, is for a core operation that closes the open collection itself (exporting a collection package): it runs the body, then opens the collection again and signals `.everything`.
- Long operations with progress and cancel: `store.core.start(.call(request))` returns a `LongOperation`; await one that modifies the collection with `store.modify(operation)` so its change is signalled.

## Checked conventions

`scripts/check.py` checks these on the source, in about a second. CI runs it first and so does `scripts/test.sh`.

- A module imports only what `MAY_IMPORT` in the script lists. A model never imports SwiftUI, UIKit or AppKit. An extension never imports `AnkiCore`, `AnkiProto` or `CollectionStore`.
- Every package is listed in `project.yml`. The app and its extensions have the same version and build number.
- `run()` subscribes before it loads, and changes to the collection go through `store.modify`, as described above.
- Every string is looked up in its package's bundle, is in its catalog, and has finished `zh-Hans` and `ja` translations. English varies by plural where a string counts a noun.
- Text uses system text styles: no SF Rounded, italics, letter-spacing, capitals, custom fonts or fixed sizes. Colours come from `HayakiAppearance`. Every `Form` and `List` sets `.hayakiScrollBackground()` (or hides the scroll background over a custom `HayakiBackground`; the Share extension is the only allow-listed exception). A file that animates reads `accessibilityReduceMotion`. See [Ink & Signal](specs/ink-and-signal.md), sections 4 and 7.
- The app has no `try!`, `as!`, `fatalError` or `print`. A comment above each `@unchecked Sendable` says why it is safe.
- No `TODO`, `FIXME` or `HACK`: finish the work, or open an issue.

The script reads text, not types, so review still has to catch:

- a string that reaches the screen through a variable or a `String` (`key = "Flag"`), a chart's `.value("Day", …)` label, an App Shortcut phrase, a `"""` text, and a string passed to our own view as `.init("…")`;
- a write whose call is in a variable (`core.perform(call)`), and a `core.start(…)` whose operation is never given to `store.modify`.

Exceptions from before a rule existed are counted in `ALLOWED` in the script. When you fix one, lower its number. Raise one only for what belongs to card content, such as a pen colour, and say so beside it.

## Tests

Tests construct a model over the real core and a throwaway collection and assert what a learner would see; the core is never mocked.

```swift
try await withTemporaryCollection { store in
    let deck = try await store.addDeck(named: "Spanish")
    try await store.addBasicNotes(count: 2, toDeck: deck)
    let model = DeckListModel(store: store)
    await model.refresh()
    #expect(...)
}
```

`CollectionTesting` provides `withTemporaryCollection`, `TemporaryFolder`, `eventually { … }` for models that update in the background, and learner-level setup actions on `CollectionStore` (`addDeck(named:)`, `addBasicNotes(count:toDeck:)`, `answerNextCard(inDeck:rating:)`, `makeDueToday(_:)`, `suspend(_:)`, `deckNames()`). Add new setup actions there, in a new file per area, so they are shared.

Real Anki packages to start from: `FixturePackage` (`.collection`, `.basicDeck`, `.clozeDeck`, `.typedAnswerDeck`) with `url` and `contents` (what each holds), `store.importFixture(_:)` to bring one in, and `store.contents()` to compare a collection with a fixture's description. They were written by the pinned core's own export code (Anki 26.09.4), not by a desktop Anki install; see `FixturePackages.swift` for what they hold and how to regenerate them. Also `addNotes(ofType:fields:toDeck:)`, `addMediaFile(named:data:)`, `cardIDs(matching:)`, `noteIDs(matching:)`, `reviewCount(matching:)` and `mediaFileNames()`. To check that two collections hold the same notes, cards, scheduling and review history (say, after a package round trip or a restore): `store.snapshot(matching:)`, compared with `#expect(a.differences(from: b) == [])`, and `mediaContents()` for the media files.

Run every package's tests with `scripts/test.sh`, or one package with `scripts/test.sh DecksFeature`. A new package with a `Tests` folder is picked up automatically, by the script and by CI.

The SyncFeature tests sync through upstream Anki's own sync server, built from the same pinned source as the core by `scripts/build-sync-server.sh` into `build/sync-server/` (a long Rust build the first time). Each test starts it on a free local port with a throwaway data folder and stops it afterwards. Without the binary those tests are skipped with a message saying how to build it; CI builds it.
