import AnkiCore
import AnkiProto
import Foundation

extension CoreClient {
    /// What the core calls the undo step of choosing the deck to study, in
    /// its own language, such as "Select Deck": the name `getUndoStatus`
    /// gives that step, and no other. Nil when its translations lack it.
    func deckSelectionStepName() async -> String? {
        struct Resources: Decodable {
            /// One Fluent file per language, the preferred one first and
            /// English last.
            let resources: [String]
        }
        let message = "browsing-select-deck = "
        guard let json = try? await i18nResources(.with { $0.modules = ["browsing"] }).json,
              let files = try? JSONDecoder().decode(Resources.self, from: json).resources
        else { return nil }
        for file in files {
            if let line = file.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix(message) }) {
                return line.dropFirst(message.count).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}
