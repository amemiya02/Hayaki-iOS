import Foundation
@testable import SyncFeature
import Testing

@Suite("Account card")
struct AccountCardTests {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func text(
        _ status: SyncModel.Status, lastSynced: Date?, transferring: Bool = false, language: String = "en"
    ) throws -> String {
        // `Bundle.module` is this test target's own; the feature's is beside it.
        let feature = try #require(Bundle(
            url: Bundle.module.bundleURL.deletingLastPathComponent().appending(path: "SyncFeature_SyncFeature.bundle")
        ))
        // English is the source language, with no table of its own: a bundle
        // without strings gives it.
        let strings = language == "en"
            ? Bundle.module
            : try #require(feature.url(forResource: language, withExtension: "lproj").flatMap(Bundle.init(url:)))
        return AccountCardStatus(
            row: SyncStatusRow(collection: status, lastSynced: lastSynced), isTransferring: transferring
        ).text(now: now, bundle: strings, locale: Locale(identifier: language))
    }

    @Test("It says when the collection last synced")
    func lastSynced() throws {
        let twoMinutesAgo = now.addingTimeInterval(-120)
        #expect(try text(.idle, lastSynced: twoMinutesAgo) == "Synced 2 min. ago")
        #expect(try text(.idle, lastSynced: twoMinutesAgo, language: "zh-Hans") == "2分钟前同步")
        #expect(try text(.idle, lastSynced: twoMinutesAgo, language: "ja") == "2 分前に同期")
        // Just now is in the past, whatever the clocks say.
        #expect(try text(.idle, lastSynced: now.addingTimeInterval(1)) == "Synced 1 sec. ago")
        #expect(try text(.idle, lastSynced: nil) == SyncStatusRow(collection: .idle, lastSynced: nil).status)
    }

    @Test("A running sync, a failure and a choice to make come before the last sync time")
    func otherStates() throws {
        let yesterday = now.addingTimeInterval(-86_400)
        #expect(try text(.synced(SyncOutcome(kind: .merged, serverMessage: nil)), lastSynced: yesterday, transferring: true) == "Syncing…")
        let oneWay = SyncStatusRow(collection: .fullSyncRequested, lastSynced: yesterday)
        #expect(oneWay.kind == .oneWay)
        #expect(try text(.choosingDirection(.downloadOnly), lastSynced: yesterday) == oneWay.status)
        #expect(try text(.fullSyncRequested, lastSynced: yesterday) == oneWay.status)
    }
}
