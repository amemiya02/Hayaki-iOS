import Foundation

/// The searches submitted in Browse, kept in the app's preferences separately
/// for each profile.
struct RecentSearches {
    static let limit = 10
    private static let key = "browseRecentSearches"

    private let profile: String
    private let defaults: UserDefaults

    /// - Parameter folder: The folder of the profile's collection, which
    ///   tells the profiles apart.
    init(folder: URL, defaults: UserDefaults) {
        profile = Self.name(of: folder)
        self.defaults = defaults
    }

    /// The profile's searches, most recent first.
    func load() -> [String] {
        saved()[profile] ?? []
    }

    /// Puts a search first, and returns the searches now kept.
    func remember(_ text: String) -> [String] {
        // Read again rather than passed in: Browse can also be open from the
        // reviewer, with a model of its own.
        var searches = saved()
        let recent = Array(([text] + (searches[profile] ?? []).filter { $0 != text }).prefix(Self.limit))
        searches[profile] = recent
        defaults.set(searches, forKey: Self.key)
        return recent
    }

    /// Every profile's searches. Those of a deleted profile, whose folder is
    /// gone, are removed here.
    private func saved() -> [String: [String]] {
        let all = defaults.dictionary(forKey: Self.key) as? [String: [String]] ?? [:]
        let current = all.filter { $0.key == profile || FileManager.default.fileExists(atPath: Self.path(of: $0.key)) }
        if current.count != all.count { defaults.set(current, forKey: Self.key) }
        return current
    }

    // The app's container can move when the app is updated, so a folder inside
    // it is named by its path from the container.
    private static let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).standardizedFileURL.path + "/"

    private static func name(of folder: URL) -> String {
        let path = folder.standardizedFileURL.path
        return path.hasPrefix(home) ? String(path.dropFirst(home.count)) : path
    }

    private static func path(of name: String) -> String {
        name.hasPrefix("/") ? name : home + name
    }
}
