// swift-tools-version: 6.2

import PackageDescription

// The app shell: opens the collection at launch and shows the sections as tabs
// on iPhone and a sidebar on iPad. The app target is only a thin entry point
// around RootView.
let package = Package(
    name: "AppShell",
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "AppShell", targets: ["AppShell"]),
    ],
    dependencies: [
        .package(path: "../AnkiCore"),
        .package(path: "../CollectionStore"),
        .package(path: "../HayakiAppearance"),
        .package(path: "../DecksFeature"),
        .package(path: "../DeckOptionsFeature"),
        .package(path: "../StudyFeature"),
        .package(path: "../BrowseFeature"),
        .package(path: "../StatisticsFeature"),
        .package(path: "../SettingsFeature"),
        .package(path: "../SyncFeature"),
        .package(path: "../PackagesFeature"),
        .package(path: "../NoteEditorFeature"),
        .package(path: "../ReminderFeature"),
        .package(path: "../ExtensionBridge"),
    ],
    targets: [
        .target(
            name: "AppShell",
            dependencies: [
                .product(name: "AnkiCore", package: "AnkiCore"),
                .product(name: "CollectionStore", package: "CollectionStore"),
                .product(name: "HayakiAppearance", package: "HayakiAppearance"),
                .product(name: "DecksFeature", package: "DecksFeature"),
                .product(name: "DeckOptionsFeature", package: "DeckOptionsFeature"),
                .product(name: "StudyFeature", package: "StudyFeature"),
                .product(name: "BrowseFeature", package: "BrowseFeature"),
                .product(name: "StatisticsFeature", package: "StatisticsFeature"),
                .product(name: "SettingsFeature", package: "SettingsFeature"),
                .product(name: "SyncFeature", package: "SyncFeature"),
                .product(name: "PackagesFeature", package: "PackagesFeature"),
                .product(name: "NoteEditorFeature", package: "NoteEditorFeature"),
                .product(name: "ReminderFeature", package: "ReminderFeature"),
                .product(name: "ExtensionBridge", package: "ExtensionBridge"),
            ],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "AppShellTests",
            dependencies: [
                "AppShell",
                .product(name: "ExtensionBridge", package: "ExtensionBridge"),
                .product(name: "SyncFeature", package: "SyncFeature"),
                .product(name: "SyncTesting", package: "SyncFeature"),
                .product(name: "CollectionTesting", package: "CollectionStore"),
                .product(name: "PackagesFeature", package: "PackagesFeature"),
                .product(name: "DecksFeature", package: "DecksFeature"),
                .product(name: "ReminderFeature", package: "ReminderFeature"),
                .product(name: "DeckOptionsFeature", package: "DeckOptionsFeature"),
                .product(name: "NoteEditorFeature", package: "NoteEditorFeature"),
                .product(name: "StudyFeature", package: "StudyFeature"),
                .product(name: "BrowseFeature", package: "BrowseFeature"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
