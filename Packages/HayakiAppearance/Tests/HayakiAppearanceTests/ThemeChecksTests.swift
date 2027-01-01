import Foundation
import HayakiAppearance
import Testing

/// The Theme checks of the Ink & Signal spec (§4.4, §4.5), run against the real
/// `Theme` and `SemanticColor` values for all ten Themes in light, dark and
/// black: the same rules as the redesign's `tools/contrast.py`, so a palette
/// change that breaks one fails here.
@Suite("Theme checks")
struct ThemeChecksTests {
    static let appearances: [ResolvedAppearance] = [.light, .dark, .black]

    /// Luminance contrast cannot tell an accent from a signal of the same
    /// lightness, so separation is a distance in OKLab, which counts
    /// lightness, chroma and hue.
    @Test(arguments: Theme.allCases, appearances)
    func theAccentStaysClearOfEverySignal(_ theme: Theme, _ appearance: ResolvedAppearance) {
        let accent = HayakiTheme(theme, appearance).accentRGB
        for signal in SemanticColor.allCases {
            let distance = SRGB.oklabDistance(accent, signal.rgb(for: appearance))
            #expect(
                distance >= 0.12,
                "\(theme) \(appearance) accent \(SRGB.hex(accent)) is \(distance) from \(signal)"
            )
        }
    }

    @Test(arguments: Theme.allCases, appearances)
    func onAccentIsReadableOnTheAccent(_ theme: Theme, _ appearance: ResolvedAppearance) {
        let resolved = HayakiTheme(theme, appearance)
        let ratio = SRGB.contrast(resolved.onAccentRGB, resolved.accentRGB)
        #expect(ratio >= 4.5, "\(theme) \(appearance) on-accent on accent: \(ratio)")
    }

    @Test(arguments: Theme.allCases, appearances)
    func theAccentStandsOutFromTheScreen(_ theme: Theme, _ appearance: ResolvedAppearance) {
        let resolved = HayakiTheme(theme, appearance)
        for background in SRGB.screenBackgrounds(resolved) {
            let ratio = SRGB.contrast(resolved.accentRGB, background)
            #expect(ratio >= 3, "\(theme) \(appearance) accent on \(SRGB.hex(background)): \(ratio)")
        }
    }

    @Test(arguments: Theme.allCases, appearances)
    func inkIsReadableOnAccentSoft(_ theme: Theme, _ appearance: ResolvedAppearance) {
        let resolved = HayakiTheme(theme, appearance)
        let ratio = SRGB.contrast(resolved.onAccentSoftRGB, resolved.accentSoftRGB)
        #expect(ratio >= 4.5, "\(theme) \(appearance) ink on accent-soft \(SRGB.hex(resolved.accentSoftRGB)): \(ratio)")
    }

    /// Zeros in a column of counts use the lowest text tone, which must still
    /// pass AA on every screen background and surface.
    @Test(arguments: Theme.allCases, appearances)
    func zeroCountsAreReadable(_ theme: Theme, _ appearance: ResolvedAppearance) {
        let resolved = HayakiTheme(theme, appearance)
        let ink = SemanticColor.tertiaryInkRGB(for: appearance)
        for background in SRGB.screenBackgrounds(resolved) + SRGB.surfaces(appearance) {
            let ratio = SRGB.contrast(ink, background)
            #expect(ratio >= 4.5, "\(theme) \(appearance) tertiary ink on \(SRGB.hex(background)): \(ratio)")
        }
    }

    /// Subtitles, captions and values, as on Welcome, More and Stats, pass AA
    /// on every screen background and surface.
    @Test(arguments: Theme.allCases, appearances)
    func secondaryTextIsReadable(_ theme: Theme, _ appearance: ResolvedAppearance) {
        let resolved = HayakiTheme(theme, appearance)
        let ink = SemanticColor.secondaryInkRGB(for: appearance)
        for background in SRGB.screenBackgrounds(resolved) + SRGB.surfaces(appearance) {
            let ratio = SRGB.contrast(ink, background)
            #expect(ratio >= 4.5, "\(theme) \(appearance) secondary ink on \(SRGB.hex(background)): \(ratio)")
        }
    }

    @Test func theInksAreTheOnesOfTheSpec() {
        #expect(SemanticColor.secondaryInkRGB(for: .light) == 0x4A5262)
        #expect(SemanticColor.secondaryInkRGB(for: .dark) == 0xB4BBC7)
        #expect(SemanticColor.secondaryInkRGB(for: .black) == 0xB4BBC7)
    }

    @Test func hayakiUsesTheHandTunedAccentSoftOfTheSpec() {
        #expect(HayakiTheme(.hayaki, .light).accentSoftRGB == 0xE3E8F1)
        #expect(HayakiTheme(.hayaki, .dark).accentSoftRGB == 0x2A3242)
        #expect(HayakiTheme(.hayaki, .black).accentSoftRGB == 0x20252F)
        #expect(HayakiTheme(.hayaki, .light).onAccentSoftRGB == 0x1E2B42)
        #expect(HayakiTheme(.hayaki, .dark).onAccentSoftRGB == 0xDCE3EE)
        #expect(HayakiTheme(.hayaki, .dark).onAccentRGB == 0x172033)
    }

    @Test func otherThemesMixAccentSoftFromTheAccentOverTheSurface() {
        // 12% over white in light mode, 16% over the dark surface otherwise.
        #expect(HayakiTheme(.sakura, .light).accentSoftRGB == SRGB.blend(0x80183C, over: 0xFFFFFF, opacity: 0.12))
        #expect(HayakiTheme(.sakura, .dark).accentSoftRGB == SRGB.blend(0xFFE8ED, over: 0x1C1C1E, opacity: 0.16))
        #expect(HayakiTheme(.sakura, .black).accentSoftRGB == SRGB.blend(0xFFE8ED, over: 0x1C1C1E, opacity: 0.16))
    }
}

/// sRGB arithmetic for the checks, from the WCAG 2.x and OKLab definitions.
enum SRGB {
    /// The backgrounds a screen draws behind its content: the grouped and
    /// plain system backgrounds with the theme's tint (including dark mode's
    /// elevated grouped background in sheets), and the theme's own canvas.
    static func screenBackgrounds(_ theme: HayakiTheme) -> [UInt32] {
        let system: [UInt32] = switch theme.appearance {
        case .light: [0xF2F2F7, 0xFFFFFF]
        case .dark: [0x000000, 0x1C1C1E]
        case .black: [0x000000]
        }
        return system.map { blend(theme.accentRGB, over: $0, opacity: theme.tintOpacity) } + [theme.canvasRGB]
    }

    /// Grouped surfaces: the secondary grouped background, and in dark mode
    /// its elevated variant in sheets.
    static func surfaces(_ appearance: ResolvedAppearance) -> [UInt32] {
        appearance == .light ? [0xFFFFFF] : [0x1C1C1E, 0x2C2C2E]
    }

    static func blend(_ foreground: UInt32, over background: UInt32, opacity: Double) -> UInt32 {
        [16, 8, 0].reduce(0) { result, shift in
            let top = Double((foreground >> shift) & 255)
            let bottom = Double((background >> shift) & 255)
            return result | UInt32((top * opacity + bottom * (1 - opacity)).rounded()) << shift
        }
    }

    static func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        let a = luminance(first)
        let b = luminance(second)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    static func luminance(_ rgb: UInt32) -> Double {
        let (r, g, b) = linear(rgb)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    static func oklabDistance(_ first: UInt32, _ second: UInt32) -> Double {
        let a = oklab(first)
        let b = oklab(second)
        return ((a.l - b.l) * (a.l - b.l) + (a.a - b.a) * (a.a - b.a) + (a.b - b.b) * (a.b - b.b)).squareRoot()
    }

    static func oklab(_ rgb: UInt32) -> (l: Double, a: Double, b: Double) {
        let (r, g, b) = linear(rgb)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }

    static func hex(_ rgb: UInt32) -> String {
        String(format: "#%06X", rgb)
    }

    private static func linear(_ rgb: UInt32) -> (Double, Double, Double) {
        let channels = [16, 8, 0].map { shift in
            let value = Double((rgb >> shift) & 255) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return (channels[0], channels[1], channels[2])
    }
}
