@testable import BrowseFeature
import CollectionStore
import CollectionTesting
import Foundation
import Testing

@Suite("Recent searches")
struct RecentSearchesTests {
    @Test("A submitted search is offered again after a relaunch, and not in another profile")
    @MainActor
    func persistsForTheProfile() async throws {
        let (defaults, name) = try Self.makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        try await withTemporaryCollection { store in
            let first = CardBrowserModel(store: store, defaults: defaults)
            first.searchText = "is:new"
            await first.submitSearch()

            let relaunched = CardBrowserModel(store: store, defaults: defaults)
            let shown = Task { await relaunched.run() }
            defer { shown.cancel() }
            try await eventually("the recent searches are loaded") { relaunched.recentSearches == ["is:new"] }

            try await withTemporaryCollection { other in
                let model = CardBrowserModel(store: other, defaults: defaults)
                model.loadRecentSearches()
                #expect(model.recentSearches.isEmpty)
            }
        }
    }

    @Test("The ten latest searches are kept, each once")
    func limit() throws {
        let (defaults, name) = try Self.makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let folder = try TemporaryFolder()
        let searches = RecentSearches(folder: folder.url, defaults: defaults)
        for number in 1...12 { _ = searches.remember("\(number)") }
        #expect(searches.load() == ["12", "11", "10", "9", "8", "7", "6", "5", "4", "3"])
        #expect(searches.remember("5") == ["5", "12", "11", "10", "9", "8", "7", "6", "4", "3"])
        #expect(searches.load().first == "5")
    }

    @Test("A deleted profile's searches are removed from the preferences")
    func deletedProfile() throws {
        let (defaults, name) = try Self.makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let kept = try TemporaryFolder()
        let deleted = kept.url.appendingPathComponent("Deleted", isDirectory: true)
        try FileManager.default.createDirectory(at: deleted, withIntermediateDirectories: true)
        _ = RecentSearches(folder: deleted, defaults: defaults).remember("tag:private")
        let searches = RecentSearches(folder: kept.url, defaults: defaults)
        _ = searches.remember("is:due")
        #expect(RecentSearches(folder: deleted, defaults: defaults).load() == ["tag:private"])

        try FileManager.default.removeItem(at: deleted)
        #expect(searches.load() == ["is:due"])
        let stored = try #require(defaults.persistentDomain(forName: name))
        #expect(!String(describing: stored).contains("tag:private"))
    }

    private static func makeDefaults() throws -> (UserDefaults, String) {
        let name = "RecentSearchesTests.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: name)), name)
    }
}
