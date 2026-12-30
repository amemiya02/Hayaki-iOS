import AnkiCore
import AnkiProto
import CollectionStore
import Foundation
import Observation

public struct CollectionBackup: Equatable, Identifiable, Sendable {
    public var id: String { name }
    public var name: String { url.lastPathComponent }
    public let date: Date
    public let url: URL

    /// The backups in `folder`, newest first.
    public static func all(in folder: URL) throws -> [CollectionBackup] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )
        return try files.compactMap { file in
            guard file.pathExtension.lowercased() == "colpkg" else { return nil }
            let values = try file.resourceValues(forKeys: keys)
            guard values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
            return CollectionBackup(date: values.contentModificationDate ?? .distantPast, url: file)
        }.sorted { lhs, rhs in
            lhs.date == rhs.date ? lhs.name > rhs.name : lhs.date > rhs.date
        }
    }
}

public struct BackupRetention: Equatable, Sendable {
    public var intervalMinutes: UInt32
    public var daily: UInt32
    public var weekly: UInt32
    public var monthly: UInt32

    public init(intervalMinutes: UInt32, daily: UInt32, weekly: UInt32, monthly: UInt32) {
        self.intervalMinutes = intervalMinutes
        self.daily = daily
        self.weekly = weekly
        self.monthly = monthly
    }

    public var isValid: Bool {
        (5...99_999).contains(intervalMinutes) && daily <= 99_999 && weekly <= 99_999 && monthly <= 99_999
    }
}

/// The backups for the collection currently open in the app.
@MainActor
@Observable
public final class BackupModel {
    public enum Status: Equatable {
        case idle
        case creating
        case created
        case unchanged
        case failed(String)
    }

    public private(set) var entries: [CollectionBackup] = []
    public private(set) var status: Status = .idle

    @ObservationIgnored private let store: CollectionStore
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let importer: PackageImportModel
    private var creatingAutomaticBackup = false

    public var isBusy: Bool { status == .creating || creatingAutomaticBackup }

    public init(store: CollectionStore, folder: URL, importer: PackageImportModel) {
        self.store = store
        self.folder = folder
        self.importer = importer
    }

    public func loadBackups() {
        do {
            try reload()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    public func createBackup() async {
        guard store.allowsNewProfileWork, !isBusy, !importer.isImporting else { return }
        status = .creating
        do {
            let created = try await store.backUp(to: folder, force: true)
            try reload()
            status = created ? .created : .unchanged
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    public func createAutomaticBackup() async {
        guard store.allowsNewProfileWork, !isBusy, !importer.isImporting else { return }
        creatingAutomaticBackup = true
        defer { creatingAutomaticBackup = false }
        do {
            if try await store.backUp(to: folder, force: false) {
                try reload()
            }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    public func prepareRestore(_ entry: CollectionBackup) async {
        guard store.allowsNewProfileWork, !isBusy, entries.contains(entry) else { return }
        // The common package importer stages the file before asking for
        // replacement, so the pre-restore backup can thin older backups.
        await importer.open(entry.url)
    }

    public func loadRetention() async -> BackupRetention? {
        do {
            let limits = try await store.core.getPreferences().backups
            return BackupRetention(intervalMinutes: limits.minimumIntervalMins,
                                   daily: limits.daily, weekly: limits.weekly, monthly: limits.monthly)
        } catch {
            status = .failed(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func saveRetention(_ retention: BackupRetention) async -> Bool {
        guard store.allowsNewProfileWork, retention.isValid, !importer.isImporting else { return false }
        do {
            try await store.modify(.setPreferences(.with {
                $0.backups.minimumIntervalMins = retention.intervalMinutes
                $0.backups.daily = retention.daily
                $0.backups.weekly = retention.weekly
                $0.backups.monthly = retention.monthly
            }))
            return true
        } catch {
            status = .failed(error.localizedDescription)
            return false
        }
    }

    private func reload() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        entries = try CollectionBackup.all(in: folder)
    }
}
