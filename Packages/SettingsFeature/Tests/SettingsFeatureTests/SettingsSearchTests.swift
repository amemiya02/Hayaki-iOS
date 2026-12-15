import Foundation
@testable import SettingsFeature
import Testing

struct SettingsSearchTests {
    private let english = Locale(identifier: "en")

    @Test func matchesVisibleDestinationsByTitleAndLocalizedSetting() {
        #expect(SettingsTopic.appearance.matches("  BLACK  THEME ", locale: english))
        #expect(SettingsTopic.reviewer.matches("二度押し", locale: Locale(identifier: "ja")))
        #expect(SettingsTopic.appearance.matches("深色", locale: Locale(identifier: "zh-Hans")))
        #expect(SettingsTopic.profiles.matches("profíles", locale: english))
        #expect(SettingsTopic.general.matches("language", locale: english))
        #expect(SettingsTopic.general.matches("言語", locale: Locale(identifier: "ja")))
        #expect(SettingsTopic.general.matches("语言", locale: Locale(identifier: "zh-Hans")))
        #expect(!SettingsTopic.about.matches("black theme", locale: english))
    }

    @Test("Without a search, More shows its five groups with every row once, in order")
    func everyRowOnce() {
        for query in ["", "   "] {
            let groups = SettingsGroup.matching(query, locale: english)
            #expect(groups.map(\.group) == [.account, .study, .collection, .app, .help])
            #expect(groups.flatMap(\.topics) == SettingsTopic.allCases)
        }
        #expect(SettingsGroup.study.topics == [.reviewer, .reminders, .noteTypes])
        #expect(SettingsGroup.collection.topics == [.importing, .exporting, .backups, .storage, .transfer])
        #expect(SettingsGroup.app.topics == [.appearance, .accessibility, .general, .advanced])
    }

    @Test("A search keeps only the rows it finds, and drops groups left empty")
    func searchFiltersRows() {
        func rows(_ query: String, _ language: String = "en") -> [SettingsTopic] {
            SettingsGroup.matching(query, locale: Locale(identifier: language)).flatMap(\.topics)
        }
        #expect(rows("theme") == [.appearance])
        #expect(rows("check database") == [.storage])
        #expect(rows("check media") == [.storage])
        #expect(rows("ankiweb") == [.sync])
        #expect(rows("switch profile") == [.profiles])
        #expect(rows("import") == [.importing, .transfer])
        #expect(rows("apkg") == [.importing, .exporting])
        #expect(rows("first day of the week") == [.general])
        #expect(rows("週の開始曜日", "ja") == [.general])
        #expect(rows("每周的第一天", "zh-Hans") == [.general])
        #expect(rows("导出", "zh-Hans") == [.exporting, .transfer])
        #expect(rows("notifications") == [.reminders])
        #expect(SettingsGroup.matching("theme", locale: english).map(\.group) == [.app])
        #expect(SettingsGroup.matching("no such setting", locale: english).isEmpty)
    }
}
