/// One theme's tokens in sRGB. Black mode reuses the dark accent.
public struct ThemePalette: Equatable, Sendable {
    public let lightAccentRGB: UInt32
    public let darkAccentRGB: UInt32
    /// Text and symbols on the dark accent: a dark ink of the theme's hue.
    /// (On the light accent they are always white.)
    public let darkOnAccentRGB: UInt32
    /// The study screen and card canvas, when the theme sets its own.
    public let lightCanvasRGB: UInt32?
    public let darkCanvasRGB: UInt32?

    public init(
        light: UInt32, dark: UInt32, onDark: UInt32, lightCanvas: UInt32? = nil, darkCanvas: UInt32? = nil
    ) {
        lightAccentRGB = light
        darkAccentRGB = dark
        darkOnAccentRGB = onDark
        lightCanvasRGB = lightCanvas
        darkCanvasRGB = darkCanvas
    }
}

/// The accent color and background tint, chosen independently of the
/// appearance (System, Light, Dark or Black). Adding a theme means adding a
/// case and its palette entry.
public enum Theme: String, CaseIterable, Identifiable, Sendable {
    case hayaki, sakura, matcha, ocean, indigo, wisteria, amber, sumi, paper, midnight

    public static let `default`: Theme = .hayaki

    public var id: String { rawValue }

    /// The accents sit at a lightness Anki's signals never use, so a theme can
    /// never be mistaken for New, Learning, Due or a Rating: in light mode a
    /// deep ink of the theme's hue (OKLab lightness 0.36–0.42), in dark and
    /// black mode a paper tinted with it (lightness 0.93–0.95). Hayaki's is
    /// the slate Card of the 0.4.2 app icon. `ThemeChecksTests` holds every theme
    /// to the spec's separation and contrast checks.
    public var palette: ThemePalette {
        switch self {
        case .hayaki: ThemePalette(light: 0x2E4266, dark: 0xECEEF2, onDark: 0x172033)
        case .sakura: ThemePalette(light: 0x80183C, dark: 0xFFE8ED, onDark: 0x30181F)
        case .matcha: ThemePalette(light: 0x254713, dark: 0xDBF0CE, onDark: 0x192411)
        case .ocean: ThemePalette(light: 0x015379, dark: 0xD4F0FF, onDark: 0x092430)
        case .indigo: ThemePalette(light: 0x1A2BA8, dark: 0xE4EBFF, onDark: 0x191F33)
        case .wisteria: ThemePalette(light: 0x4E318C, dark: 0xECE7FF, onDark: 0x221C31)
        case .amber: ThemePalette(light: 0x593701, dark: 0xFEEDC9, onDark: 0x291F08)
        case .sumi: ThemePalette(light: 0x4A4A4F, dark: 0xE6E6F6, onDark: 0x202026)
        case .paper:
            ThemePalette(light: 0x5E3401, dark: 0xFFEBD4, onDark: 0x2C1D0A, lightCanvas: 0xF6F1E7, darkCanvas: 0x1E1A15)
        case .midnight:
            ThemePalette(light: 0x024F56, dark: 0xC2F3F5, onDark: 0x032627, lightCanvas: 0xEEF3FA, darkCanvas: 0x0B1426)
        }
    }
}

/// What the appearance setting resolves to on screen.
public enum ResolvedAppearance: Hashable, Sendable {
    case light, dark, black
}
