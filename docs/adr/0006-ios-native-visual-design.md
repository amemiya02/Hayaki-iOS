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

## Amendment, December 2026: Ink & Signal

The [Ink & Signal redesign](../specs/ink-and-signal.md) keeps the rule of this ADR (parity covers behaviour; the look follows iOS) and changes five visuals that the rule had fixed. The craft standards above are superseded where they differ:

- **Signal colours.** Ratings and counts no longer use the system `.red`, `.orange`, `.green` and `.blue`: Hard `#FF9500` and Good `#34C759` reach only 2.2:1 on white. `SemanticColor` uses Anki's tuned signals, shared with Android (New and Easy `#1F5BC4`, Learning and Again `#B3261E`, Due and Good `#1B6E3A`, Hard `#7A5900`; dark `#A8C7FA`, `#F2B8B5`, `#8BD8A0`, `#F0C36D`), all at least 4.5:1.
- **No SF Rounded.** Numbers use the text style's own design with `.monospacedDigit()`. SF Rounded was the one place the app looked unlike iOS, and next to CJK text it read as a second typeface.
- **Colour means one thing.** The accent never marks a count, a Rating or a status. Filtered Decks get a funnel glyph instead of the accent, a Deck that is done for today gets a neutral check instead of a green one (green means Due), and the current Deck is marked by a bookmark glyph and weight.
- **Study bar.** The tinted capsule on the active queue and the 3 pt gradient progress bar become an underline under the active count and a 2 pt progress line in `ink-2`. The counts carry their words ("8 new · 1 learning · 12 due").
- **No glass on Rating buttons.** Contrast cannot hold over Liquid Glass, so each Rating button sits on an opaque tint of its signal colour, composited once over the surface. Show Answer and toolbar controls keep Liquid Glass.

The tab bar's bottom accessory also changes owner: it shows the Study action whenever no sync runs (iOS 26.1 and later, iPhone) and the sync strip while one runs. That supersedes the accessory rule in [ios-ui-redesign.md](../specs/ios-ui-redesign.md#sync).
