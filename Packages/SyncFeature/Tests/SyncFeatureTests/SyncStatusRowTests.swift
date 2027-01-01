import CollectionTesting
import Foundation
@testable import SyncFeature
import Testing

/// What the collection and media rows on the Sync screen show for each state.
@MainActor
@Suite("Sync status rows")
struct SyncStatusRowTests {
    private let progress = MediaSyncProgress(checked: "Checked: 12", added: "Added: 3↑ 1↓", removed: "Removed: 0↑ 0↓")
    private let failure = SyncFailure(reason: .unreachable, message: "Could not reach the server.", detail: "timed out")

    @Test("Every media state has its own icon and status text")
    func mediaStatesAreDistinct() {
        let states: [MediaSyncStatus] = [
            .idle, .syncing(nil), .synced, .cancelled, .interrupted, .failed(nil),
        ]
        let rows = states.map { SyncStatusRow(media: $0, lastSynced: nil) }
        #expect(Set(rows.map(\.status)).count == states.count)
        #expect(Set(rows.map(\.systemImage)).count == states.count)
    }

    @Test("Media progress counts appear inline in the row while media syncs")
    func mediaProgressIsInline() {
        let row = SyncStatusRow(media: .syncing(progress), lastSynced: nil)
        #expect(row.isRunning)
        #expect(row.progressDetail == "Checked: 12 · Added: 3↑ 1↓ · Removed: 0↑ 0↓")
        #expect(SyncStatusRow(media: .syncing(nil), lastSynced: nil).progressDetail == nil)
        #expect(!SyncStatusRow(media: .synced, lastSynced: nil).isRunning)
    }

    @Test("A media failure carries its reason for the row below; a failure from a previous launch has none")
    func mediaFailureReason() {
        #expect(SyncStatusRow(media: .failed(failure), lastSynced: nil).failure == failure)
        #expect(SyncStatusRow(media: .failed(nil), lastSynced: nil).failure == nil)
        #expect(SyncStatusRow(media: .failed(nil), lastSynced: nil).kind == .failed)
        #expect(SyncStatusRow(media: .interrupted, lastSynced: nil).kind == .interrupted)
    }

    @Test("The collection row shows determinate progress for uploads and downloads with a known size")
    func collectionProgress() {
        #expect(SyncStatusRow(collection: .syncing(.uploading(transferred: 25, total: 100)), lastSynced: nil).fraction == 0.25)
        #expect(SyncStatusRow(collection: .syncing(.downloading(transferred: 200, total: 100)), lastSynced: nil).fraction == 1)
        #expect(SyncStatusRow(collection: .syncing(.uploading(transferred: 0, total: 0)), lastSynced: nil).fraction == nil)
        let exchanging = SyncStatusRow(collection: .syncing(.syncing(detail: "Added/modified: 3↑ 0↓")), lastSynced: nil)
        #expect(exchanging.isRunning)
        #expect(exchanging.fraction == nil)
        #expect(exchanging.progressDetail == "Added/modified: 3↑ 0↓")
    }

    @Test("The collection row is synced after a sync, and before one only when an earlier sync is known")
    func collectionSynced() {
        let earlier = Date(timeIntervalSince1970: 1_000)
        let synced = SyncStatusRow(collection: .synced(SyncOutcome(kind: .merged, serverMessage: nil)), lastSynced: earlier)
        #expect(synced.status == SyncStatusRow(collection: .idle, lastSynced: earlier).status)
        #expect(synced.lastSynced == earlier)
        #expect(synced.status != SyncStatusRow(collection: .idle, lastSynced: nil).status)
    }

    @Test("A collection failure keeps its reason, and a cancelled sync reads as interrupted, not failed")
    func collectionFailure() {
        let failed = SyncStatusRow(collection: .failed(failure), lastSynced: nil)
        #expect(failed.kind == .failed)
        #expect(failed.failure == failure)
        let cancelled = SyncStatusRow(collection: .failed(SyncFailure(reason: .cancelled)), lastSynced: nil)
        #expect(cancelled.kind == .cancelled)
        #expect(cancelled.systemImage == SyncStatusRow(media: .cancelled, lastSynced: nil).systemImage)
        #expect(cancelled.failure?.reason == .cancelled)
    }

    private final class BundleToken {}

    private func bundle(_ language: String) throws -> Bundle {
        // English is the source language, with no .lproj table in SyncFeature.
        if language == "en" { return Bundle(for: BundleToken.self) }
        let url = try #require(Bundle.module.url(forResource: language, withExtension: "lproj"))
        return try #require(Bundle(url: url))
    }

    @Test(
        "The signed-in section heading says Account for AnkiWeb and Your Sync Server only for a custom server",
        arguments: [
            ("en", "Account", "Your Sync Server"),
            ("zh-Hans", "账户", "你的同步服务器"),
            ("ja", "アカウント", "同期サーバー"),
        ]
    )
    func signedInSectionHeading(language: String, ankiWeb: String, selfHosted: String) throws {
        let bundle = try bundle(language)
        let locale = Locale(identifier: language)
        let ankiWebAccount = SyncAccount(server: nil, userName: "alice@example.com", hostKey: "key")
        let customAccount = SyncAccount(server: URL(string: "https://sync.example.org/"), userName: "alice", hostKey: "key")

        #expect(SyncStatusRow.accountHeading(for: ankiWebAccount, bundle: bundle, locale: locale) == ankiWeb)
        #expect(SyncStatusRow.accountHeading(for: customAccount, bundle: bundle, locale: locale) == selfHosted)
    }

    @Test("Added profiles save pre-download backups in Profile Backups, not Backups")
    func backupFolderNameMatchesProfile() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let defaultBackups = folder.url.appendingPathComponent("Backups", isDirectory: true)
            let addedProfileID = UUID()
            let profileBackups = folder.url
                .appendingPathComponent("Profile Backups", isDirectory: true)
                .appendingPathComponent(addedProfileID.uuidString, isDirectory: true)

            let defaultModel = SyncModel(
                store: store, backupFolder: defaultBackups,
                storage: MemoryAccountStorage(nil), network: { .unmetered }
            )
            let addedModel = SyncModel(
                store: store, backupFolder: profileBackups,
                storage: MemoryAccountStorage(nil), profileID: addedProfileID, network: { .unmetered }
            )
            let folderOnlyAdded = SyncModel(
                store: store, backupFolder: profileBackups,
                storage: MemoryAccountStorage(nil), network: { .unmetered }
            )

            #expect(defaultModel.backupFolderName == "Backups")
            #expect(addedModel.backupFolderName == "Profile Backups")
            #expect(folderOnlyAdded.backupFolderName == "Profile Backups")
        }
    }

    @Test(
        "The post-download backup message names Backups or Profile Backups in all three languages",
        arguments: [
            (
                "en",
                "A backup of your previous collection was saved in the Backups folder.",
                "A backup of your previous collection was saved in the Profile Backups folder."
            ),
            (
                "zh-Hans",
                "已将原集合的备份保存到 Backups 文件夹。",
                "已将原集合的备份保存到 Profile Backups 文件夹。"
            ),
            (
                "ja",
                "以前のコレクションのバックアップを「Backups」フォルダに保存しました。",
                "以前のコレクションのバックアップを「Profile Backups」フォルダに保存しました。"
            ),
        ]
    )
    func downloadBackupMessageNamesTheActualFolder(
        language: String, defaultExpected: String, profileExpected: String
    ) throws {
        let bundle = try bundle(language)
        let locale = Locale(identifier: language)
        let downloaded = SyncModel.Status.synced(SyncOutcome(kind: .downloaded, serverMessage: nil))
        let merged = SyncModel.Status.synced(SyncOutcome(kind: .merged, serverMessage: nil))

        #expect(SyncStatusRow.collectionMessage(
            for: downloaded, backedUpBeforeDownload: true, backupFolderName: "Backups",
            bundle: bundle, locale: locale
        ) == defaultExpected)
        #expect(SyncStatusRow.collectionMessage(
            for: downloaded, backedUpBeforeDownload: true, backupFolderName: "Profile Backups",
            bundle: bundle, locale: locale
        ) == profileExpected)
        #expect(SyncStatusRow.collectionMessage(
            for: downloaded, backedUpBeforeDownload: false, backupFolderName: "Profile Backups",
            bundle: bundle, locale: locale
        ) == nil)
        #expect(SyncStatusRow.collectionMessage(
            for: merged, backedUpBeforeDownload: true, backupFolderName: "Profile Backups",
            bundle: bundle, locale: locale
        ) == nil)
    }
}
