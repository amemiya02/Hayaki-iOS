import SwiftUI

/// A theme resolved for the appearance on screen: system backgrounds plus the
/// theme's accent and its faint tint.
public struct HayakiTheme: Hashable, Sendable {
    public let theme: Theme
    public let appearance: ResolvedAppearance

    public init(_ theme: Theme, _ appearance: ResolvedAppearance) {
        self.theme = theme
        self.appearance = appearance
    }

    /// The accent in sRGB. Black mode reuses the dark accent.
    public var accentRGB: UInt32 {
        appearance == .light ? theme.palette.lightAccentRGB : theme.palette.darkAccentRGB
    }
    public var accent: Color { Color(hayakiRGB: accentRGB) }

    /// Text and symbols on an accent fill, such as a prominent button's label:
    /// white on the deep light-mode accents, the theme's dark ink on the paper
    /// accents of dark and black mode.
    public var onAccentRGB: UInt32 {
        appearance == .light ? 0xFFFFFF : theme.palette.darkOnAccentRGB
    }
    public var onAccent: Color { Color(hayakiRGB: onAccentRGB) }

    /// A quiet accent fill for a selected or secondary control: the accent at
    /// 12% (light) or 16% (dark and black) over the surface, opaque. Hayaki
    /// uses its hand-tuned values.
    public var accentSoftRGB: UInt32 {
        if theme == .hayaki {
            switch appearance {
            case .light: return 0xE3E8F1
            case .dark: return 0x2A3242
            case .black: return 0x20252F
            }
        }
        return switch appearance {
        case .light: Self.blend(accentRGB, over: Self.surfaceRGB(for: .light), opacity: 0.12)
        case .dark, .black: Self.blend(accentRGB, over: Self.surfaceRGB(for: appearance), opacity: 0.16)
        }
    }
    public var accentSoft: Color { Color(hayakiRGB: accentSoftRGB) }

    /// Text and symbols on ``accentSoft``: the primary label, or Hayaki's
    /// hand-tuned ink of its own hue.
    public var onAccentSoftRGB: UInt32 {
        switch (theme, appearance) {
        case (.hayaki, .light): 0x1E2B42
        case (.hayaki, _): 0xDCE3EE
        case (_, .light): 0x000000
        case (_, _): 0xFFFFFF
        }
    }
    public var onAccentSoft: Color { Color(hayakiRGB: onAccentSoftRGB) }

    /// The surface in sRGB, for opaque tokens composited over it: the system's
    /// secondary grouped background, which black mode keeps.
    static func surfaceRGB(for appearance: ResolvedAppearance) -> UInt32 {
        appearance == .light ? 0xFFFFFF : 0x1C1C1E
    }

    /// How strongly the accent tints the screen background. Black mode keeps
    /// a pure black background.
    public var tintOpacity: Double {
        switch appearance {
        case .light: 0.04
        case .dark: 0.06
        case .black: 0
        }
    }

    /// The theme's own study screen and card canvas, if it sets one.
    /// Black mode always keeps pure black.
    public var canvasOverrideRGB: UInt32? {
        switch appearance {
        case .light: theme.palette.lightCanvasRGB
        case .dark: theme.palette.darkCanvasRGB
        case .black: nil
        }
    }

    /// The study screen's background in sRGB (`systemBackground` plus the tint,
    /// or the theme's canvas), for the card page's canvas.
    public var canvasRGB: UInt32 {
        if let canvasOverrideRGB { return canvasOverrideRGB }
        switch appearance {
        case .light: return Self.blend(accentRGB, over: 0xFFFFFF, opacity: tintOpacity)
        case .dark: return Self.blend(accentRGB, over: 0x000000, opacity: tintOpacity)
        case .black: return 0x000000
        }
    }

    /// Card and section surfaces.
    public var surface: Color { Color.hayakiSecondaryGroupedBackground }

    static func blend(_ foreground: UInt32, over background: UInt32, opacity: Double) -> UInt32 {
        [16, 8, 0].reduce(0) { result, shift in
            let top = Double((foreground >> shift) & 255)
            let bottom = Double((background >> shift) & 255)
            return result | UInt32((top * opacity + bottom * (1 - opacity)).rounded()) << shift
        }
    }
}

/// Colors that carry meaning: Anki's signals for the New, Learning and Due
/// counts and the four Ratings. They are never themed, so they stay the same
/// in every theme, and each reaches at least 4.5:1 on the app's backgrounds
/// and on its own tint.
public enum SemanticColor: CaseIterable, Sendable {
    case new, learning, due, again, hard, good, easy

    /// The signal in sRGB. Dark and black mode share one value.
    public func rgb(for appearance: ResolvedAppearance) -> UInt32 {
        let (light, dark): (UInt32, UInt32) = switch self {
        case .new, .easy: (0x1F5BC4, 0xA8C7FA)
        case .learning, .again: (0xB3261E, 0xF2B8B5)
        case .due, .good: (0x1B6E3A, 0x8BD8A0)
        case .hard: (0x7A5900, 0xF0C36D)
        }
        return appearance == .light ? light : dark
    }

    /// The signal, following the light or dark appearance of the view it is
    /// drawn in.
    public var color: Color {
        Color(hayakiLight: rgb(for: .light), dark: rgb(for: .dark))
    }

    /// The opaque tint behind a Rating button or the study bar's Undo chip,
    /// in sRGB: the signal composited once over the surface, so its label
    /// keeps its contrast over any background, Liquid Glass included.
    /// Black mode has its own, darker tints.
    public func tintRGB(for appearance: ResolvedAppearance) -> UInt32 {
        switch (self, appearance) {
        case (.new, .light), (.easy, .light): 0xD5DEED
        case (.new, .dark), (.easy, .dark): 0x353E4F
        case (.new, .black), (.easy, .black): 0x2D3440
        case (.learning, .light), (.again, .light): 0xE4D9DD
        case (.learning, .dark), (.again, .dark): 0x3F3C45
        case (.learning, .black), (.again, .black): 0x373237
        case (.due, .light), (.good, .light): 0xD4E0E0
        case (.due, .dark), (.good, .dark): 0x314142
        case (.due, .black), (.good, .black): 0x293634
        case (.hard, .light): 0xDEDEDA
        case (.hard, .dark): 0x3F3E3B
        case (.hard, .black): 0x37332C
        }
    }

    public func tint(for appearance: ResolvedAppearance) -> Color {
        Color(hayakiRGB: tintRGB(for: appearance))
    }

    /// Secondary text on a tint, such as a Rating's interval: opaque, unlike
    /// the system's secondary label, so it stays readable on every tint.
    public static func secondaryOnTintRGB(for appearance: ResolvedAppearance) -> UInt32 {
        secondaryInkRGB(for: appearance)
    }

    public static func secondaryOnTint(for appearance: ResolvedAppearance) -> Color {
        Color(hayakiRGB: secondaryOnTintRGB(for: appearance))
    }

    /// Captions, values and icons beside the main text (`ink-2` of the
    /// spec): opaque and at least 4.5:1 on every background, which the
    /// system's secondary label is not.
    public static func secondaryInkRGB(for appearance: ResolvedAppearance) -> UInt32 {
        appearance == .light ? 0x4A5262 : 0xB4BBC7
    }

    /// ``secondaryInkRGB(for:)``, following the light or dark appearance of
    /// the view it is drawn in.
    public static var secondaryInk: Color {
        Color(hayakiLight: secondaryInkRGB(for: .light), dark: secondaryInkRGB(for: .dark))
    }

    /// A count of zero, so a column of counts stays readable: the lowest text
    /// tone, opaque and at least 4.5:1 on every background, which the
    /// system's tertiary label is not.
    public static func tertiaryInkRGB(for appearance: ResolvedAppearance) -> UInt32 {
        appearance == .light ? 0x5F6777 : 0x8D95A3
    }

    /// ``tertiaryInkRGB(for:)``, following the light or dark appearance of the
    /// view it is drawn in.
    public static var tertiaryInk: Color {
        Color(hayakiLight: tertiaryInkRGB(for: .light), dark: tertiaryInkRGB(for: .dark))
    }
}

/// Which system background a screen uses.
public enum HayakiBackgroundStyle: Sendable {
    /// `systemGroupedBackground`, for lists and forms.
    case grouped
    /// `systemBackground`, for the study screen.
    case plain
}

/// A system background with the theme tint over it.
public struct HayakiBackground: View {
    @Environment(\.hayakiTheme) private var theme
    private let style: HayakiBackgroundStyle

    public init(_ style: HayakiBackgroundStyle = .grouped) {
        self.style = style
    }

    public var body: some View {
        if theme.appearance == .black {
            Color.black
        } else if style == .plain, let canvas = theme.canvasOverrideRGB {
            Color(hayakiRGB: canvas)
        } else {
            (style == .grouped ? Color.hayakiGroupedBackground : Color.hayakiPlainBackground)
                .overlay(theme.accent.opacity(theme.tintOpacity))
        }
    }
}

extension Color {
    /// A color from an sRGB value such as a theme token.
    public init(hayakiRGB rgb: UInt32) {
        self.init(
            .sRGB,
            red: Double(rgb >> 16) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255
        )
    }

    /// A color with one sRGB value in light appearance and another in dark,
    /// resolved by the view it is drawn in.
    init(hayakiLight light: UInt32, dark: UInt32) {
        func component(_ rgb: UInt32, _ shift: UInt32) -> CGFloat {
            CGFloat((rgb >> shift) & 255) / 255
        }
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: component(rgb, 16), green: component(rgb, 8), blue: component(rgb, 0), alpha: 1)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: component(rgb, 16), green: component(rgb, 8), blue: component(rgb, 0), alpha: 1)
        })
        #endif
    }

    #if canImport(UIKit)
    static var hayakiGroupedBackground: Color { Color(uiColor: .systemGroupedBackground) }
    static var hayakiPlainBackground: Color { Color(uiColor: .systemBackground) }
    static var hayakiSecondaryGroupedBackground: Color { Color(uiColor: .secondarySystemGroupedBackground) }
    #else
    static var hayakiGroupedBackground: Color { Color(nsColor: .windowBackgroundColor) }
    static var hayakiPlainBackground: Color { Color(nsColor: .textBackgroundColor) }
    static var hayakiSecondaryGroupedBackground: Color { Color(nsColor: .controlBackgroundColor) }
    #endif
}

private struct HayakiThemeKey: EnvironmentKey {
    static let defaultValue: HayakiTheme? = nil
}

public extension EnvironmentValues {
    var hayakiTheme: HayakiTheme {
        get { self[HayakiThemeKey.self] ?? HayakiTheme(.default, colorScheme == .dark ? .dark : .light) }
        set { self[HayakiThemeKey.self] = newValue }
    }
}

public extension View {
    func hayakiAppearance() -> some View {
        modifier(AppearanceModifier())
    }

    /// Keep the native scroll controls, using the tinted grouped background behind them.
    func hayakiScrollBackground() -> some View {
        scrollContentBackground(.hidden)
            .hayakiBackground(.grouped)
    }

    /// Fill the screen behind this view with a tinted system background.
    func hayakiBackground(_ style: HayakiBackgroundStyle = .grouped) -> some View {
        background { HayakiBackground(style).ignoresSafeArea() }
    }

    /// The style for counts, intervals and times: the text style's own design
    /// with monospaced digits, so columns of numbers line up.
    func hayakiNumeric() -> some View {
        monospacedDigit()
    }
}

private struct AppearanceModifier: ViewModifier {
    @Environment(\.colorScheme) private var systemColorScheme
    private var settings = AppearanceSettings()

    func body(content: Content) -> some View {
        let theme = settings.resolved(for: systemColorScheme)
        content
            // Fill the screen so a small view (such as a loading spinner)
            // does not get a background rectangle of its own.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .hayakiBackground(.grouped)
            .environment(\.hayakiTheme, theme)
            .tint(theme.accent)
            .preferredColorScheme(settings.preferredColorScheme)
    }
}

public extension View {
    /// Gives a prominent button's label the theme's `onAccent` color, so it
    /// stays readable on the light dark-mode accents (the system label is
    /// always white). Light mode keeps the system label, which also dims
    /// when the button is disabled.
    func hayakiProminentLabel() -> some View {
        modifier(ProminentLabelModifier())
    }
}

private struct ProminentLabelModifier: ViewModifier {
    @Environment(\.hayakiTheme) private var theme

    func body(content: Content) -> some View {
        if theme.appearance == .light {
            content
        } else {
            content.foregroundStyle(theme.onAccent)
        }
    }
}
