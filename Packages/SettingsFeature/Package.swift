// swift-tools-version: 6.2

import PackageDescription

// Settings: sync, backups, reminders, the transfer guide and About.
let package = Package(
    name: "SettingsFeature",
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "SettingsFeature", targets: ["SettingsFeature"]),
    ],
    dependencies: [
        .package(path: "../AnkiCore"),
        .package(path: "../CollectionStore"),
        .package(path: "../HayakiAppearance"),
        .package(path: "../PackagesFeature"),
        .package(path: "../SyncFeature"),
        .package(path: "../ReminderFeature"),
        .package(path: "../StatisticsFeature"),
        .package(path: "../StudyFeature"),
        .package(path: "../NoteEditorFeature"),
    ],
    targets: [
        .target(
            name: "SettingsFeature",
            dependencies: [
                .product(name: "AnkiCore", package: "AnkiCore"),
                .product(name: "CollectionStore", package: "CollectionStore"),
                .product(name: "HayakiAppearance", package: "HayakiAppearance"),
                .product(name: "PackagesFeature", package: "PackagesFeature"),
                .product(name: "SyncFeature", package: "SyncFeature"),
                .product(name: "ReminderFeature", package: "ReminderFeature"),
                .product(name: "StatisticsFeature", package: "StatisticsFeature"),
                .product(name: "StudyFeature", package: "StudyFeature"),
                .product(name: "NoteEditorFeature", package: "NoteEditorFeature"),
            ],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "SettingsFeatureTests",
            dependencies: [
                "SettingsFeature",
                .product(name: "CollectionTesting", package: "CollectionStore"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
