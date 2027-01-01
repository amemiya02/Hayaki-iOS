import Foundation
import Testing

/// Enforces the Engine's agreed Simplified Chinese and Japanese terminology for
/// Bury, Suspend, Mature, Young, and New across every string catalog in the
/// repository (Ink & Signal §7.2).
@Suite("Terminology across string catalogs")
struct TerminologyCatalogTests {
    private struct Catalog {
        let relativePath: String
        let module: String
        let strings: [String: Entry]
    }

    private struct Entry {
        let shouldTranslate: Bool
        let zhHans: [String]
        let ja: [String]
    }

    private static var repoRoot: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent() // AppShellTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // AppShell
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repo root
    }

    private static func loadCatalogs() throws -> [Catalog] {
        let root = repoRoot
        let roots = ["Packages", "App", "Extensions"].map { root.appending(path: $0) }
        let manager = FileManager.default
        var found: [Catalog] = []
        for base in roots {
            guard let enumerator = manager.enumerator(
                at: base,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let url as URL in enumerator {
                if ["Generated", "Frameworks", "WebAssets", "target", "build", ".build", ".swiftpm"].contains(url.lastPathComponent) {
                    enumerator.skipDescendants()
                    continue
                }
                guard url.lastPathComponent == "Localizable.xcstrings" else { continue }
                let data = try Data(contentsOf: url)
                let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                let rawStrings = try #require(object["strings"] as? [String: [String: Any]])
                let rootPrefix = root.path(percentEncoded: false).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let fullPath = url.path(percentEncoded: false).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let relative = fullPath.hasPrefix(rootPrefix + "/")
                    ? String(fullPath.dropFirst(rootPrefix.count + 1))
                    : fullPath
                let parts = relative.split(separator: "/").map(String.init)
                let module = parts.first == "Packages" && parts.count > 1 ? parts[1] : parts.dropLast().joined(separator: "/")
                var entries: [String: Entry] = [:]
                for (key, value) in rawStrings {
                    let shouldTranslate = (value["shouldTranslate"] as? Bool) ?? true
                    let localizations = value["localizations"] as? [String: Any] ?? [:]
                    entries[key] = Entry(
                        shouldTranslate: shouldTranslate,
                        zhHans: Self.translatedValues(in: localizations["zh-Hans"]),
                        ja: Self.translatedValues(in: localizations["ja"])
                    )
                }
                found.append(Catalog(relativePath: relative, module: module, strings: entries))
            }
        }
        return found.sorted { $0.relativePath < $1.relativePath }
    }

    private static func translatedValues(in node: Any?) -> [String] {
        guard let dictionary = node as? [String: Any] else { return [] }
        var values: [String] = []
        if let unit = dictionary["stringUnit"] as? [String: Any],
           let value = unit["value"] as? String {
            values.append(value)
        }
        for (key, child) in dictionary where key != "stringUnit" {
            values.append(contentsOf: translatedValues(in: child))
        }
        return values
    }

    private static func matchesWord(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    @Test("All string catalogs in the repository are inspected")
    func findsAllCatalogs() throws {
        let catalogs = try Self.loadCatalogs()
        let modules = Set(catalogs.map(\.module))
        for required in ["StudyFeature", "BrowseFeature", "DeckOptionsFeature", "DecksFeature", "StatisticsFeature", "SyncFeature"] {
            #expect(modules.contains(required), "Missing catalog for \(required)")
        }
    }

    @Test("Bury, Unbury, and Buried use the Engine's words consistently")
    func buryTerminology() throws {
        let buryFooter = "When you study a card, other cards of the same note wait until the next day."
        let deckOptionSiblingKeys: Set<String> = [
            "Burying", "Bury new siblings", "Bury review siblings", "Bury interday learning siblings", buryFooter,
        ]
        var violations: [String] = []
        for catalog in try Self.loadCatalogs() {
            for (key, entry) in catalog.strings where entry.shouldTranslate {
                let isUnbury = Self.matchesWord(#"\bunbury\b"#, in: key)
                let isBuried = Self.matchesWord(#"\bburied\b"#, in: key)
                let isBury = Self.matchesWord(#"\b(bury|burying)\b"#, in: key) || key == buryFooter
                guard isUnbury || isBuried || isBury else { continue }

                for value in entry.zhHans {
                    if value.contains("暂缓") {
                        violations.append("\(catalog.relativePath) [zh-Hans] \(key): uses 暂缓 (\(value))")
                    }
                    if isUnbury && !value.contains("取消搁置") {
                        violations.append("\(catalog.relativePath) [zh-Hans] \(key): expected 取消搁置 (\(value))")
                    } else if isBuried && !value.contains("已搁置") {
                        violations.append("\(catalog.relativePath) [zh-Hans] \(key): expected 已搁置 (\(value))")
                    } else if !value.contains("搁置") {
                        violations.append("\(catalog.relativePath) [zh-Hans] \(key): expected 搁置 (\(value))")
                    }
                }

                for value in entry.ja {
                    if value.contains("保留") || value.contains("延期") {
                        violations.append("\(catalog.relativePath) [ja] \(key): uses forbidden 保留/延期 (\(value))")
                    }
                    if isUnbury {
                        if !value.contains("今日の学習に戻す") {
                            violations.append("\(catalog.relativePath) [ja] \(key): expected 今日の学習に戻す (\(value))")
                        }
                    } else if catalog.module == "DeckOptionsFeature", deckOptionSiblingKeys.contains(key) {
                        let stems = ["除外", "戻す", "同じ日に表示しない", "出題を分ける"]
                        if !stems.contains(where: value.contains) {
                            violations.append("\(catalog.relativePath) [ja] \(key): missing Deck Options bury stem (\(value))")
                        }
                    } else {
                        if !value.contains("今日の学習から除外") {
                            violations.append("\(catalog.relativePath) [ja] \(key): expected 今日の学習から除外 (\(value))")
                        }
                    }
                }
            }
        }
        #expect(violations.isEmpty, "Bury terminology mismatches:\n\(violations.joined(separator: "\n"))")
    }

    @Test("Suspend, Suspended, and Unsuspend use the Engine's words consistently")
    func suspendTerminology() throws {
        var violations: [String] = []
        for catalog in try Self.loadCatalogs() {
            for (key, entry) in catalog.strings where entry.shouldTranslate {
                let isUnsuspend = Self.matchesWord(#"\bunsuspend(ed)?\b"#, in: key)
                let isSuspended = Self.matchesWord(#"\bsuspended\b"#, in: key)
                let isSuspend = Self.matchesWord(#"\bsuspend\b"#, in: key)
                guard isUnsuspend || isSuspended || isSuspend else { continue }

                for value in entry.zhHans {
                    if isUnsuspend && !value.contains("取消暂停") {
                        violations.append("\(catalog.relativePath) [zh-Hans] \(key): expected 取消暂停 (\(value))")
                    } else if !value.contains("暂停") {
                        violations.append("\(catalog.relativePath) [zh-Hans] \(key): expected 暂停 (\(value))")
                    }
                }

                for value in entry.ja {
                    if value.contains("保留") || value.contains("対象外") || value.contains("一時停止") {
                        violations.append("\(catalog.relativePath) [ja] \(key): uses forbidden 保留/対象外/一時停止 (\(value))")
                    }
                    if isUnsuspend {
                        if !value.contains("休止を解除") {
                            violations.append("\(catalog.relativePath) [ja] \(key): expected 休止を解除 (\(value))")
                        }
                    } else if key == "Suspended" || key == "Separate Suspended and Buried Cards" {
                        if !value.contains("休止中") {
                            violations.append("\(catalog.relativePath) [ja] \(key): expected 休止中 (\(value))")
                        }
                    } else if !value.contains("休止") {
                        violations.append("\(catalog.relativePath) [ja] \(key): expected 休止 (\(value))")
                    }
                }
            }
        }
        #expect(violations.isEmpty, "Suspend terminology mismatches:\n\(violations.joined(separator: "\n"))")
    }

    @Test("Mature and Young use the Engine's words in full")
    func matureAndYoungTerminology() throws {
        var violations: [String] = []
        for catalog in try Self.loadCatalogs() {
            for (key, entry) in catalog.strings where entry.shouldTranslate {
                if Self.matchesWord(#"\bmature\b"#, in: key) {
                    for value in entry.zhHans {
                        if value.contains("成熟") || !value.contains("已熟练") {
                            violations.append("\(catalog.relativePath) [zh-Hans] \(key): expected 已熟练 (\(value))")
                        }
                    }
                    for value in entry.ja {
                        if value.contains("熟成") || value.contains("成熟") || !value.contains("定着") {
                            violations.append("\(catalog.relativePath) [ja] \(key): expected 定着 (\(value))")
                        }
                    }
                }
                if Self.matchesWord(#"\byoung\b"#, in: key) {
                    for value in entry.zhHans {
                        if value.contains("未熟练") || value.contains("欠熟練") || !value.contains("欠熟练") {
                            violations.append("\(catalog.relativePath) [zh-Hans] \(key): expected 欠熟练 (\(value))")
                        }
                    }
                    for value in entry.ja {
                        if value.contains("未熟") || !value.contains("定着前") {
                            violations.append("\(catalog.relativePath) [ja] \(key): expected 定着前 (\(value))")
                        }
                    }
                }
            }
        }
        #expect(violations.isEmpty, "Mature/Young terminology mismatches:\n\(violations.joined(separator: "\n"))")
    }

    @Test("New count and queue labels use 未学习/新規 while New Cards stays 新卡片/新規カード")
    func newTerminology() throws {
        let countAndQueueKeys: Set<String> = [
            "deck_column_new", "New", "new", "%lld new",
            "%lld new, %lld learning, %lld due",
            "%lld new, %lld learning, %lld due.",
            "%lld new, %lld learning, %lld due, current: %@.",
            "%lld new, %lld learning, %lld due, about %@.",
            "%lld new, %lld learning, %lld due, current: %@, about %@.",
        ]
        var violations: [String] = []
        for catalog in try Self.loadCatalogs() {
            for (key, entry) in catalog.strings where entry.shouldTranslate {
                if countAndQueueKeys.contains(key) {
                    for value in entry.zhHans {
                        if value.contains("新卡片") || !value.contains("未学习") {
                            violations.append("\(catalog.relativePath) [zh-Hans] \(key): expected 未学习 (\(value))")
                        }
                    }
                    for value in entry.ja {
                        if !value.contains("新規") {
                            violations.append("\(catalog.relativePath) [ja] \(key): expected 新規 (\(value))")
                        }
                    }
                } else if key == "New Cards" {
                    for value in entry.zhHans where value != "新卡片" {
                        violations.append("\(catalog.relativePath) [zh-Hans] \(key): expected 新卡片 (\(value))")
                    }
                    for value in entry.ja where value != "新規カード" {
                        violations.append("\(catalog.relativePath) [ja] \(key): expected 新規カード (\(value))")
                    }
                }
            }
        }
        #expect(violations.isEmpty, "New terminology mismatches:\n\(violations.joined(separator: "\n"))")
    }
}
