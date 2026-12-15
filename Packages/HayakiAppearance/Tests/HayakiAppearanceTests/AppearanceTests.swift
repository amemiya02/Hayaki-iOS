import Foundation
import HayakiAppearance
import SwiftUI
import Testing

@MainActor
struct AppearanceTests {
    @Test func systemFollowsEachSystemAppearanceAndKeepsItsOwnNightChoice() {
        withDefaults { defaults in
            let settings = AppearanceSettings(store: defaults)
            #expect(settings.mode == .system)
            #expect(settings.resolved(for: .light).appearance == .light)
            #expect(settings.resolved(for: .dark).appearance == .dark)
            #expect(settings.preferredColorScheme == nil)

            settings.systemNightMode = .black
            settings.mode = .light
            #expect(AppearanceSettings(store: defaults).resolved(for: .dark).appearance == .light)
            #expect(settings.systemNightMode == .black)
            settings.mode = .dark
            #expect(AppearanceSettings(store: defaults).resolved(for: .light).appearance == .dark)
            #expect(settings.systemNightMode == .dark)
            settings.mode = .black
            #expect(AppearanceSettings(store: defaults).resolved(for: .light).appearance == .black)

            settings.mode = .system
            let reopened = AppearanceSettings(store: defaults)
            #expect(reopened.resolved(for: .light).appearance == .light)
            #expect(reopened.resolved(for: .dark).appearance == .black)
            #expect(reopened.preferredColorScheme == nil)
        }
    }

    @Test func hayakiIsTheDefaultThemeAndEveryThemeIsKeptAcrossLaunches() {
        withDefaults { defaults in
            #expect(AppearanceSettings(store: defaults).theme == .hayaki)
            for theme in Theme.allCases {
                AppearanceSettings(store: defaults).theme = theme
                #expect(AppearanceSettings(store: defaults).theme == theme)
                #expect(AppearanceSettings(store: defaults).resolved(for: .light).theme == theme)
            }
        }
    }

    @Test func theTenThemesFromTheSpecAreOfferedInOrder() {
        #expect(Theme.allCases == [
            .hayaki, .sakura, .matcha, .ocean, .indigo, .wisteria, .amber, .sumi, .paper, .midnight,
        ])
    }

    @Test func anExistingAppearanceChoiceIsKeptAndGetsTheDefaultTheme() {
        withDefaults { defaults in
            // What earlier versions stored: the mode, then the night choice.
            defaults.set("black/black", forKey: "hayaki.appearance")
            let settings = AppearanceSettings(store: defaults)
            #expect(settings.mode == .black)
            #expect(settings.systemNightMode == .black)
            #expect(settings.theme == .hayaki)
            #expect(settings.resolved(for: .light) == HayakiTheme(.hayaki, .black))
        }
    }

    @Test func anUnknownStoredThemeFallsBackToHayaki() {
        withDefaults { defaults in
            defaults.set("shu", forKey: "hayaki.theme")
            #expect(AppearanceSettings(store: defaults).theme == .hayaki)
        }
    }

    @Test func themeAndAppearanceCombineFreely() {
        withDefaults { defaults in
            let settings = AppearanceSettings(store: defaults)
            settings.theme = .sakura
            settings.mode = .black
            #expect(settings.mode == .black)
            #expect(settings.theme == .sakura)
            settings.mode = .light
            #expect(settings.theme == .sakura)
            #expect(settings.resolved(for: .dark) == HayakiTheme(.sakura, .light))
        }
    }

    private func withDefaults(_ body: (UserDefaults) -> Void) {
        let name = "HayakiAppearanceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        body(defaults)
    }
}

extension AppearanceTests {
    @Test func theDefaultHayakiThemeUsesTheIconSlateAsItsAccent() {
        #expect(HayakiTheme(.hayaki, .light).accentRGB == 0x2E4266)
        #expect(HayakiTheme(.hayaki, .dark).accentRGB == 0xECEEF2)
        // Black mode reuses the dark accent.
        #expect(HayakiTheme(.hayaki, .black).accentRGB == 0xECEEF2)
    }

    @Test func eachThemeHasItsOwnAccentInLightAndDark() {
        #expect(HayakiTheme(.sumi, .light).accentRGB == 0x4A4A4F)
        #expect(HayakiTheme(.sumi, .black).accentRGB == 0xE6E6F6)
        #expect(HayakiTheme(.ocean, .dark).accentRGB == 0xD4F0FF)
        let lightAccents = Set(Theme.allCases.map { HayakiTheme($0, .light).accentRGB })
        #expect(lightAccents.count == Theme.allCases.count)
    }

    @Test func theTintIsFaintInLightAndDarkAndAbsentInBlack() {
        #expect(HayakiTheme(.hayaki, .light).tintOpacity == 0.04)
        #expect(HayakiTheme(.hayaki, .dark).tintOpacity == 0.06)
        #expect(HayakiTheme(.hayaki, .black).tintOpacity == 0)
    }

    @Test func everyAccentIsReadableOnItsBackgrounds() {
        // iOS system backgrounds: systemBackground and systemGroupedBackground with
        // the tint, then secondarySystemGroupedBackground for surfaces. Paper and
        // Midnight add their own canvas.
        let systemBackgrounds: [ResolvedAppearance: [UInt32]] = [
            .light: [0xFFFFFF, 0xF2F2F7],
            .dark: [0x000000, 0x1C1C1E],
            .black: [0x000000, 0x1C1C1E],
        ]
        for theme in Theme.allCases {
            for (appearance, backgrounds) in systemBackgrounds {
                let resolved = HayakiTheme(theme, appearance)
                var all = backgrounds.map { SRGB.blend(resolved.accentRGB, over: $0, opacity: resolved.tintOpacity) }
                all += backgrounds
                all.append(resolved.canvasRGB)
                for background in all {
                    #expect(
                        SRGB.contrast(resolved.accentRGB, background) >= 4.5,
                        "\(theme) \(appearance) accent on \(String(format: "%06X", background))"
                    )
                }
            }
        }
    }

    @Test func prominentButtonLabelsAreReadableOnEveryAccent() {
        for theme in Theme.allCases {
            for appearance in [ResolvedAppearance.light, .dark, .black] {
                let resolved = HayakiTheme(theme, appearance)
                #expect(
                    SRGB.contrast(resolved.onAccentRGB, resolved.accentRGB) >= 4.5,
                    "\(theme) \(appearance) label on accent"
                )
            }
        }
    }

    @Test func theCardCanvasMatchesTheTintedStudyBackground() {
        #expect(HayakiTheme(.hayaki, .light).canvasRGB == 0xF7F7F9)
        #expect(HayakiTheme(.hayaki, .dark).canvasRGB == 0x0E0E0F)
        #expect(HayakiTheme(.hayaki, .black).canvasRGB == 0x000000)
    }

    @Test func onlyPaperAndMidnightChangeTheCardCanvas() {
        #expect(HayakiTheme(.paper, .light).canvasRGB == 0xF6F1E7)
        #expect(HayakiTheme(.paper, .dark).canvasRGB == 0x1E1A15)
        #expect(HayakiTheme(.midnight, .light).canvasRGB == 0xEEF3FA)
        #expect(HayakiTheme(.midnight, .dark).canvasRGB == 0x0B1426)
        // Black stays pure black in every theme.
        #expect(HayakiTheme(.midnight, .black).canvasRGB == 0x000000)
        let overriding = Theme.allCases.filter { $0.palette.lightCanvasRGB != nil || $0.palette.darkCanvasRGB != nil }
        #expect(overriding == [.paper, .midnight])
        for theme in Theme.allCases where !overriding.contains(theme) {
            let resolved = HayakiTheme(theme, .light)
            #expect(resolved.canvasRGB == SRGB.blend(resolved.accentRGB, over: 0xFFFFFF, opacity: resolved.tintOpacity))
        }
    }

    @Test func ratingAndCountColorsAreAnkisTunedSignals() {
        let expected: [(SemanticColor, light: UInt32, dark: UInt32)] = [
            (.new, 0x1F5BC4, 0xA8C7FA), (.easy, 0x1F5BC4, 0xA8C7FA),
            (.learning, 0xB3261E, 0xF2B8B5), (.again, 0xB3261E, 0xF2B8B5),
            (.due, 0x1B6E3A, 0x8BD8A0), (.good, 0x1B6E3A, 0x8BD8A0),
            (.hard, 0x7A5900, 0xF0C36D),
        ]
        for (signal, light, dark) in expected {
            #expect(signal.rgb(for: .light) == light, "\(signal)")
            #expect(signal.rgb(for: .dark) == dark, "\(signal)")
            #expect(signal.rgb(for: .black) == dark, "\(signal)")
        }
    }

    @Test func eachRatingSharesItsCountsTint() {
        for appearance in [ResolvedAppearance.light, .dark, .black] {
            #expect(SemanticColor.again.tintRGB(for: appearance) == SemanticColor.learning.tintRGB(for: appearance))
            #expect(SemanticColor.good.tintRGB(for: appearance) == SemanticColor.due.tintRGB(for: appearance))
            #expect(SemanticColor.easy.tintRGB(for: appearance) == SemanticColor.new.tintRGB(for: appearance))
        }
        #expect(SemanticColor.new.tintRGB(for: .light) == 0xD5DEED)
        #expect(SemanticColor.learning.tintRGB(for: .dark) == 0x3F3C45)
        #expect(SemanticColor.due.tintRGB(for: .black) == 0x293634)
        #expect(SemanticColor.hard.tintRGB(for: .light) == 0xDEDEDA)
        #expect(SemanticColor.hard.tintRGB(for: .dark) == 0x3F3E3B)
        #expect(SemanticColor.hard.tintRGB(for: .black) == 0x37332C)
    }

    @Test func ratingLabelsAndIntervalsAreReadableOnTheirTints() {
        for signal in SemanticColor.allCases {
            for appearance in [ResolvedAppearance.light, .dark, .black] {
                let tint = signal.tintRGB(for: appearance)
                #expect(
                    SRGB.contrast(signal.rgb(for: appearance), tint) >= 4.5,
                    "\(signal) \(appearance) label on its tint"
                )
                #expect(
                    SRGB.contrast(SemanticColor.secondaryOnTintRGB(for: appearance), tint) >= 4.5,
                    "\(signal) \(appearance) interval on its tint"
                )
            }
        }
    }

    @Test func signalsAreReadableOnTheSystemBackgrounds() {
        // systemBackground, systemGroupedBackground and the grouped surface.
        let backgrounds: [ResolvedAppearance: [UInt32]] = [
            .light: [0xFFFFFF, 0xF2F2F7],
            .dark: [0x000000, 0x1C1C1E, 0x2C2C2E],
            .black: [0x000000, 0x1C1C1E],
        ]
        for signal in SemanticColor.allCases {
            for (appearance, colors) in backgrounds {
                for background in colors {
                    #expect(
                        SRGB.contrast(signal.rgb(for: appearance), background) >= 4.5,
                        "\(signal) \(appearance) on \(String(format: "%06X", background))"
                    )
                }
            }
        }
    }
}
