# Android parity covers behavior, not visual design

[ADR 0005](0005-android-parity.md) makes Android Hayaki the acceptance baseline for what a learner can do. That baseline covers features and behavior only: every Android capability must exist and be reachable on iOS, but colors, layout, typography, control placement and entry points follow iOS 26 conventions (system semantic colors, Liquid Glass, standard navigation and toolbars) and may differ freely from Android's Material 3 design. We chose this because a literal port of the Material palette and Android layouts made the app feel like a web page or an Android app on iPhone.

## Consequences

- The Material 3 palette in `HayakiTheme` is replaced, not tuned.
- A parity review checks that an Android feature exists and can be found on iOS, not that it looks or sits the same.

## Shared Hayaki brand

Starting with joint release `0.2.0`, this repository maintains the [brand manifest](../brand/manifest.json) for both editions. It identifies the icon artwork and the ten theme palettes. Android vendors its platform resources from a recorded iOS revision. The Core Loop is reviewed on both platforms using the same collection. Each platform implements its own controls and input behaviour. See the [joint release checks](../specs/ios-acceptance.md#joint-release-020).

## iOS 26 Visual Craft Standards

- **Today Summary & Deck List**: Today's summary pairs a 46pt spring-animated daily progress ring with SF Rounded tabular totals and a 6pt segmented queue proportion bar (New / Learning / Due). Top-level decks use medium weight, filtered decks carry the theme accent, and finished decks display a subtle green completion check instead of empty space.
- **Study Experience**: A crisp 3pt gradient progress bar runs beneath the navigation bar; remaining counters highlight the active card's queue with a tinted capsule; answer reveal settles over 140ms (0ms with Reduce Motion); dark card ink uses soft `#f2f2f7` and calm dark diff tints.
- **Liquid Glass & Tactile Feedback**: `AnswerBar` morphs smoothly between Show Answer and ratings inside a shared `GlassEffectContainer` (`@Namespace` + `.glassEffectID`), with `.good` subtly anchored and differentiated `.sensoryFeedback` on reveal and every rating. Theme swatches use `theme.onAccent` for AA+ checkmark legibility across Light, Dark, and Black.
