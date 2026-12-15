import HayakiAppearance
import SwiftUI

/// The icon for a row on More: a plain SF Symbol in secondary ink.
///
/// Monochrome, so a settings row never borrows the colour of a signal (green Due, red
/// Learning, amber Hard) and never looks like a status.
struct SettingsIcon: Hashable, Sendable {
    let symbol: String

    static let profiles = SettingsIcon(symbol: "person")

    static let general = SettingsIcon(symbol: "gearshape")
    static let appearance = SettingsIcon(symbol: "circle.lefthalf.filled")
    static let accessibility = SettingsIcon(symbol: "accessibility")
    static let reviewer = SettingsIcon(symbol: "rectangle.portrait.on.rectangle.portrait")

    static let sync = SettingsIcon(symbol: "arrow.triangle.2.circlepath")
    static let backups = SettingsIcon(symbol: "clock.arrow.circlepath")
    static let storage = SettingsIcon(symbol: "internaldrive")

    static let importing = SettingsIcon(symbol: "square.and.arrow.down")
    static let exporting = SettingsIcon(symbol: "square.and.arrow.up")

    static let reminders = SettingsIcon(symbol: "bell")

    static let noteTypes = SettingsIcon(symbol: "list.bullet.rectangle.portrait")
    static let advanced = SettingsIcon(symbol: "gearshape.2")
    static let developer = SettingsIcon(symbol: "hammer")

    static let transfer = SettingsIcon(symbol: "arrow.left.arrow.right")
    static let help = SettingsIcon(symbol: "questionmark.circle")
    static let about = SettingsIcon(symbol: "info.circle")

    static let all: [SettingsIcon] = [
        .profiles, .general, .appearance, .accessibility, .reviewer, .sync, .backups, .storage,
        .importing, .exporting, .reminders, .noteTypes, .advanced, .developer, .transfer, .help, .about,
    ]
}

/// Draws a row's label with its ``SettingsIcon`` in place of whatever icon the row brought.
///
/// Rows owned by other packages (Sync, Profiles) keep their own labels; this only decides how
/// they look here.
struct SettingsIconLabelStyle: LabelStyle {
    let icon: SettingsIcon
    /// One width for every symbol, so the row titles line up.
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 29

    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            Image(systemName: icon.symbol)
                .font(.body)
                .foregroundStyle(SemanticColor.secondaryInk)
                .frame(width: width)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    /// Shows every label in this row with the given More icon.
    func settingsIcon(_ icon: SettingsIcon) -> some View {
        labelStyle(SettingsIconLabelStyle(icon: icon))
            .labeledContentStyle(SettingsIconLabeledContentStyle(icon: icon))
    }
}

/// Lays out a row that pairs its label with a value (Profiles, Sync, Appearance, About) the way
/// the system does, and gives the label the More icon: the system's own style does not pass
/// the row's label style on to the label.
struct SettingsIconLabeledContentStyle: LabeledContentStyle {
    let icon: SettingsIcon

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
                .labelStyle(SettingsIconLabelStyle(icon: icon))
            Spacer()
            configuration.content
                .foregroundStyle(SemanticColor.secondaryInk)
        }
    }
}
