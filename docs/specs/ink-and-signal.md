# Hayaki redesign, December 2026: Ink & Signal

One interface model for Android and iOS, built from the audit of 0.4.2. Platform idiom stays native: Material 3 Expressive on Android, iOS 26 with Liquid Glass on iOS. What the two share is the information each screen shows, the order it shows it in, and what colour means.

Prototype: `prototype/index.html` shows every screen side by side; `prototype/play.html` opens one at a time. Serve the folder over HTTP to use them (see `prototype/README.md`).

## Contents

1. [What changes, in short](#1-what-changes-in-short)
2. [Principles](#2-principles)
3. [Information architecture](#3-information-architecture)
4. [Foundations](#4-foundations)
5. [Components](#5-components)
6. [Screens](#6-screens)
7. [Accessibility and localization](#7-accessibility-and-localization)
8. [Platform implementation notes](#8-platform-implementation-notes)
9. [Migration plan](#9-migration-plan)
10. [Decisions for the owner](#10-decisions-for-the-owner)
11. [Audit traceability](#11-audit-traceability)

## 1. What changes, in short

| Today (0.4.2) | Redesign |
| --- | --- |
| Teal accent from the retired icon; on Android the dark accent and Due green are near-identical mint (OKLab distance 0.059), and every Theme's accent sits as close to some signal | Default theme taken from the current icon: slate ink on mist. Colour is reserved for Anki's signals (New, Learning, Due, Ratings). The accent marks only actions and selection, and every Theme's accent sits at a lightness the signals never use. |
| Today card fills 30–50% of the home screen; the number of cards appears four times; two Study buttons near the top | A one-line Today strip above the Deck list. One Study action in the thumb zone: on iPhone the tab bar accessory, on Android an extended FAB. |
| `+` FAB opens a four-item menu on Android; Add Note sits in a toolbar on iOS | `+` opens Add Note on both. Deck creation, Filtered Decks, shared Decks and import live in one overflow menu. |
| Rating feedback covers the next Card (iOS toast for 2 s, Android icon for 800 ms) | A small Undo chip in the study bar: "↶ Good · 3d". It never overlaps the Card and is the undo button. |
| Finished screen ends the session; nothing points to other Decks still due | "Continue with Languages · 4" when another Deck has Cards; otherwise "Back to Decks" and when the next Card is due. |
| iOS rating colours fail WCAG AA (2.2:1 for Hard and Good) | Tuned signal colours, all ≥ 4.5:1 on their tinted buttons in every mode. |
| More: 15 rows on iOS, 3 on Android | The same five groups on both, with Sync and the account at the top. |

Nothing is removed except the iOS streak, which becomes Days studied ([decision 2](#10-decisions-for-the-owner)). Every other destination of 0.4.2 has a place in [§3.3](#33-destination-map-nothing-removed).

## 2. Principles

1. **The Core Loop comes first.** Open, study, finish, go on. Every screen either starts that loop or gets out of its way. The Study action is always one tap away and always in reach of the thumb.
2. **Colour is a signal, not decoration.** Blue means New, red means Learning and Again, green means Due and Good, amber means Hard. Nothing else uses those hues. The theme accent fills what you press first and marks what is selected. It is never the only thing that marks a control.
3. **Say each fact once, where it is used.** The remaining count lives in the Study action and the Today strip, not in four places. The study bar shows the counts for this session; Decks shows them per Deck.
4. **Tell people what happens next.** Finished, empty and caught-up states say when Cards come back and offer the next useful step.
5. **Native first, same meaning.** A SwiftUI user sees iOS controls, a Compose user sees Material controls. The same screen shows the same information in the same order on both (iOS [ADR-0006](../../docs/adr/0006-ios-native-visual-design.md): parity covers behaviour, not visual design).

Constraints carried over unchanged: the Engine is never modified; Anki's words are used verbatim (Note, Card, Deck, Note Type, Card Template, Filtered Deck, Custom Study, Again/Hard/Good/Easy); Card Content is never restyled; Anki Pages get Harmonisation only; English, Chinese and Japanese ship together; 48 dp and 44 pt targets; WCAG AA; hierarchy by size and weight only.

## 3. Information architecture

### 3.1 Navigation

Four destinations on both platforms, unchanged: **Decks, Browse, Stats, More**.

| | iOS 26 | Android |
| --- | --- | --- |
| Bar | `TabView` with `Tab` items; `.tabViewStyle(.sidebarAdaptable)` kept for iPad; `.tabBarMinimizeBehavior(.onScrollDown)` | Material 3 `NavigationBar`; `NavigationRail` at medium width and up (Phase 5) |
| Primary action | iPhone on iOS 26.1 and later: the tab bar accessory holds the Study action on every tab, and gives way to the sync strip while a sync runs. iOS 26.0 and iPad: a floating glass Study button on Decks ([§5.2](#52-study-action)) | `ExtendedFloatingActionButton` "Study 36" on Decks, collapsing to an icon on scroll |
| Add Note | `+` in the Decks and Browse toolbars, top trailing (Browse as today) | `+` icon action in the Decks top app bar |
| Overflow | `⋯` menu in the Decks toolbar | `⋮` overflow in the Decks top app bar |
| Sync | Toolbar button with status, only once an account exists; the sync strip in the accessory, as in 0.4.2 | Top app bar action with status, only once an account exists |

Browse keeps its tab and label. On iOS, `Tab(role: .search)` was considered and rejected: it would rename Browse to Search and move it to the trailing slot, and Browse is an Anki word.

### 3.2 Entry points into the Core Loop

| Start | Where it is | What it studies |
| --- | --- | --- |
| Study action (accessory, floating button or extended FAB) | Thumb zone, always visible on Decks | All Decks with Cards due, current Deck first. On iOS its context menu adds "Study {Deck}" for the current Deck and Custom Study. On Android those two are on the Deck row, and TalkBack offers them as custom actions on the FAB. |
| Tap a Deck row | Deck list | That Deck and its children |
| Continue with {Deck} | Finished screen | The next Deck with Cards due, in list order |
| Widget, notification, shortcut | System | Unchanged |

### 3.3 Destination map: nothing removed

| Destination | iOS 0.4.2 | Android 0.4.2 | Redesign (both) |
| --- | --- | --- | --- |
| Study all Decks | "Study All" in Today card | "Study All" in Today card | Study action |
| Study current Deck | "Study Now · Deck" | "Study · Deck" | Study action context menu; tap the Deck row |
| Add Note | Decks and Browse toolbars | FAB menu → Add | `+` in the Decks bar; iOS keeps `+` in Browse |
| Create Deck | Decks toolbar menu | FAB menu | Decks overflow → Create Deck |
| Create Filtered Deck | Decks toolbar menu | FAB menu | Decks overflow → Create Filtered Deck |
| Get Shared Decks | Decks toolbar menu | FAB menu | Decks overflow → Get Shared Decks |
| Import / Export | Decks toolbar menu, including Text Import and Text Export | Overflow | Decks overflow → Import, Export, and on iOS Text Import and Text Export; also More → Collection |
| Search Decks, Undo | — | Overflow | Decks overflow, Android, as today |
| Check Database, Check Media, Empty Cards | More | Overflow → Check | Decks overflow on Android, as today; More → Collection on iOS, as today |
| Sync | Toolbar badge; sync strip in the tab bar accessory; More row 6 | Top bar | Decks bar (with account), the account card at the top of More, and on iOS the sync strip, unchanged |
| Deck actions: Deck Options, Rename, Delete, Export, Custom Study, Create Subdeck, Reminders, Rebuild and Empty (Filtered Decks) | Row context menu; also Move | Row long press; also Unbury, Create Shortcut, Browse Cards, Edit Description, Add | Unchanged on each platform, plus the Finished screen for Custom Study, Deck Options and Unbury |
| Profiles | More, first row | Settings → Switch Profile | Account card in More → Profiles |
| General, Appearance, Accessibility | More | Settings | More → App |
| Reviewer / Studying, Controls | More → Reviewer | Settings → Studying, Controls | More → Study → Reviewer (Controls kept as its own page on Android) |
| Daily Reminder, Deck Review Reminders | More | Settings → Review reminders | More → Study → Reminders |
| Note Types | More | Overflow → Note Types | More → Study → Note Types |
| Backups, Manage Space, Transfer Guide | More | Settings → Backups; overflow → Create backup, Restore backup | More → Collection; Android's Create backup and Restore backup move from the overflow into More → Collection → Backups |
| Transfer with a file | More → Transfer Guide | Welcome screen link | Welcome footer link on both, and More → Collection → Transfer Guide |
| Advanced | More | Settings | More → App → Advanced |
| Developer Options | More (Debug builds only) | Settings (when enabled) | Unchanged rules: Debug builds on iOS; Android's existing enable switch |
| Help, About | More | More | More → Help |
| Stats: Calendar, True Retention, Deck or search scope, Export PDF | Stats | Anki Page, with Deck filter and PDF export | Kept ([§6.6](#66-stats)) |
| Streak | Stats tile | Not shown (`DESIGN.md` forbids it) | Removed on iOS; Days studied instead ([decision 2](#10-decisions-for-the-owner)) |
| Settings search | `searchable` on More | Search field in Settings | Search field at the top of More on both |

## 4. Foundations

### 4.1 Colour model

Three layers, each with one job:

- **Neutrals** carry everything: canvas, surfaces, text, hairlines.
- **Signals** say what a number or Rating means: New, Learning, Due, and the four Ratings, plus Flags. Shared by all themes, so a Theme can never collide with them.
- **Accent** marks the thing you can press first and the thing that is selected. Taken from the Theme.

Rules:

1. Signal hues appear only as text, small marks (dots, bars, the Flag stripe) or tints of 10–14%. Never as a fill behind white text.
2. The accent never colours a count, a Rating or a status.
3. "Done" uses a neutral check. Green means Due, not success.
4. The current Deck is marked with an accent bookmark glyph and weight, not a coloured name.
5. The Theme decides only the accent, the accent-soft fill and an optional canvas tint, within the lightness bands of [§4.5](#45-the-other-nine-themes). Signals and neutrals do not change between Themes.
6. The accent alone never marks a control. In dark mode the accent is paper and reads like `ink` (luminance ratio 1.01), so a text button is set in the button weight (semibold on iOS, medium on Android), an inline link is underlined, and filled or tinted buttons carry their shape.

### 4.2 Default theme "Hayaki", re-derived from the icon

The 0.4.2 icon ("Index Fold") is a paper Card (#FAF8F4) with a terracotta bookmark (#D37253), in front of a slate-blue Card (#3D5A8A), on mist (#E8EDF3). The default Theme takes its ink from the slate Card and its canvas from the mist. The terracotta stays in the icon only; in the interface it would read as Learning red. Since January 2027 the icon is the kana は in ink (#22324F) on paper (#FDFCFA to #F1EEE8) with a vermilion seal (#E9643E); the tokens below did not change with it.

| Token | Light | Dark | Black |
| --- | --- | --- | --- |
| `accent` | #2E4266 | #ECEEF2 | #ECEEF2 |
| `on-accent` | #FFFFFF | #172033 | #172033 |
| `accent-soft` | #E3E8F1 | #2A3242 | #20252F |
| `on-accent-soft` | #1E2B42 | #DCE3EE | #DCE3EE |
| `canvas` | #F3F5F8 | #0E1116 | #000000 |
| `surface` | #FFFFFF | #171B22 | #0E1014 |
| `surface-2` | #E9EDF2 | #222833 | #191C22 |
| `hairline` | #D9DEE6 | #2E3440 | #262A31 |
| `ink` | #141922 | #ECEFF4 | #ECEFF4 |
| `ink-2` | #4A5262 | #B4BBC7 | #B4BBC7 |
| `ink-3` | #5F6777 | #8D95A3 | #8D95A3 |

Dark mode inverts the accent to paper: the Study action is a pale pill on a near-black canvas. Lightness and chroma separate it from the signals, not luminance contrast. Paper is near-white and almost grey (OKLab lightness 0.95, chroma 0.01); the dark signals sit at lightness 0.82–0.84 with chroma 0.07–0.12. Its OKLab distance to the nearest signal (Learning) is 0.134. 0.4.2's mint was 0.059 from Due on Android.

On iOS, canvas and surfaces may stay on the system grouped backgrounds with the Theme's existing tint (4% in light mode, 6% in dark, none in black); the values above are the reference and what Android uses. Every `Form` and `List` in the iOS app (pushed screens and sheets included) applies `.hayakiScrollBackground()` so the Theme's canvas never falls back to system grey.

### 4.3 Signal colours (all Themes)

| Signal | Light | Dark and Black | Used for |
| --- | --- | --- | --- |
| New, Easy | #1F5BC4 | #A8C7FA | New count, Easy Rating |
| Learning, Again | #B3261E | #F2B8B5 | Learning count, Again Rating, leech |
| Due, Good | #1B6E3A | #8BD8A0 | Due count, Good Rating |
| Hard | #7A5900 | #F0C36D | Hard Rating |
| Flags 1–7 | Android's current tuned values | same | Flag stripe and Browse filter only |

Rating buttons: label in the signal colour on a 10% (light) or 14% (dark, black) tint of it over `surface-2`. The tint is opaque. It is composited once over `surface-2` and stored as its own token (`tint-new`, `tint-learning`, `tint-due`, `tint-hard`). Rating buttons and the Undo chip use that token, never a translucent fill or `.glass`, so the contrast below holds over any background, Liquid Glass included.

### 4.4 Contrast, verified

Measured with the WCAG 2.x formula (`tools/contrast.py`):

| Pair | Light | Dark | Black |
| --- | --- | --- | --- |
| `ink-3` (lowest text) on `canvas` / `surface` / `surface-2` | ≥ 4.84 | ≥ 4.90 | ≥ 5.66 |
| Every signal on `canvas` / `surface` / `surface-2` | ≥ 5.33 | ≥ 8.61 | ≥ 9.93 |
| `on-accent` on `accent` | 10.06 | 14.01 | 14.01 |
| `on-accent-soft` on `accent-soft` | 11.54 | 9.96 | 11.90 |
| Rating label on its tint (New/Learning/Due/Hard) | 4.62 / 4.75 / 4.65 / 4.78 | 6.25 / 6.33 / 6.32 / 6.48 | 7.28 / 7.35 / 7.43 / 7.61 |
| Interval (`ink-2`) on Rating tint | ≥ 5.71 | ≥ 5.53 | ≥ 6.48 |
| Accent against the nearest signal, all ten Themes (OKLab distance, not a ratio) | ≥ 0.120 | ≥ 0.120 | ≥ 0.120 |

For comparison, 0.4.2 on iOS: Hard #FF9500 on white 2.20, Good #34C759 2.22, Again #FF3B30 3.55, Easy #007AFF 4.02.

### 4.5 The other nine Themes

Rules 1–6 keep the accent off counts and Ratings. But the accent still fills the Study action next to the Due column, so the colour itself must stay clear of the signals. In 0.4.2 every Theme's accent is within 0.11 (OKLab) of a signal in light or dark mode. All four signals sit at mid lightness (0.48–0.50 in light mode, 0.82–0.84 in dark), so the rule works on lightness:

- Light mode: the accent is a deep ink of the Theme's hue, OKLab lightness 0.36–0.42.
- Dark and Black: the accent is a paper tinted with the Theme's hue, lightness 0.93–0.95, chroma at most 0.05.
- Each Theme keeps its hue and canvas. `accent-soft` is the accent at 12% (light) or 16% (dark) over `surface`, with `ink` text. Hayaki keeps the hand-tuned values of §4.2.

`tools/contrast.py` checks all ten in every mode: OKLab distance ≥ 0.12 to every signal, `on-accent` ≥ 4.5, accent against canvas ≥ 3, `ink` on `accent-soft` ≥ 4.5. All pass.

| Theme | Light, 0.4.2 → redesign | Dark, 0.4.2 → redesign |
| --- | --- | --- |
| Hayaki | #2C776E → #2E4266 | #7ED6CA → #ECEEF2 |
| Sakura | #B04663 → #80183C | #FF9DB7 → #FFE8ED |
| Matcha | #50743F → #254713 | #A8CF8E → #DBF0CE |
| Ocean | #0A6E9E → #015379 | #5EC4F0 → #D4F0FF |
| Indigo | #3A5BD9 → #1A2BA8 | #8FA8FF → #E4EBFF |
| Wisteria | #745AB9 → #4E318C | #B9A3F5 → #ECE7FF |
| Amber | #916019 → #593701 | #F5C451 → #FEEDC9 |
| Sumi | #4A4A4F (unchanged) | #C7C7CC → #E6E6F6 |
| Paper | #8A5A2B → #5E3401 | #D9A86C → #FFEBD4 |
| Midnight | #1A757F → #024F56 | #5EE6EE → #C2F3F5 |

Themes become quieter: Matcha is a deep moss and a pale sage rather than a bright green. That trade is the point (see [decision 9](#10-decisions-for-the-owner)).

### 4.6 Type

| Role | iOS | Android | Use |
| --- | --- | --- | --- |
| Screen title | `.largeTitle` bold (system large title) | `titleLarge` (22 sp) in a `TopAppBar` | Decks, Browse, Stats, More |
| Section | `.headline` | `titleMedium` | Group headers, Finished headline |
| Body | `.body` | `bodyLarge` | Deck names, rows, settings |
| Secondary | `.subheadline` | `bodyMedium` | Today strip, captions |
| Caption | `.footnote` | `labelMedium` | Column headers, intervals |
| Numbers | `.monospacedDigit()` on the role above | `fontFeatureSettings = "tnum"` | All counts, intervals, times |

SF Rounded is dropped: in 0.4.2 it was the only place the app looked unlike its platform, and the numbers gained nothing from it (this needs the ADR-0006 amendment, [decision 7](#10-decisions-for-the-owner)). Android uses a small top app bar: a `LargeTopAppBar` would push the first Deck back down. No italics, no all-caps, no letter-spacing (letter-spacing 0 on Android, which also fixes Material's tracking on CJK labels).

### 4.7 Space, shape, motion

- Spacing scale: 4, 8, 12, 16, 20, 24, 32, 40. Screen margins 16 (compact) and 20 (iOS inset grouped). Related items 8 apart, groups 24.
- Shape: iOS follows system concentric corners (lists, sheets, glass). Android: list groups 20 dp outer / 4 dp inner (segmented), buttons fully rounded, Rating buttons 16 dp.
- Motion: answering ≤ 120 ms (unchanged); Undo chip expand 180 ms, hold 1600 ms, collapse 220 ms; Deck expand 200 ms; Today bar fill 300 ms. With Reduce Motion (iOS) or Remove Animations (Android) every transition becomes a 150 ms crossfade or none.
- Haptics: unchanged (Rating, Undo, end of session).

### 4.8 Iconography

Monochrome everywhere outside the icon: SF Symbols on iOS, Material Symbols Rounded on Android, in `ink-2`. The coloured icon tiles on iOS More are removed; they borrowed signal hues and made settings look like status.

## 5. Components

Each component lists its job, its anatomy, and how each platform builds it.

### 5.1 Today strip

Replaces the Today card (ring, totals, queue bar, two buttons).

- Line 1, `body` semibold: "36 cards left · about 14 min". Minutes come from `Scheduler.eta` on Android (already used by the study bar) and the same revlog query on iOS; if no estimate is available the line shows the count alone. On iOS the time is in hours and minutes from 60 minutes on ("about 2 hr 37 min"), also when spoken.
- Line 2: a 6 pt / 6 dp bar in four segments: studied (`ink-3` at 40%), New, Learning, Due. Rounded ends, 2 pt gaps.
- Line 3, `secondary`: "● 9 studied  ● 12 new  ● 4 learning  ● 20 due", in the order of the bar. Studied is left out while it is 0; a queue at 0 keeps its place with its dot at 40% and its text in `ink-3`. Dots in signal colours, words in `ink-2`; the words carry the meaning, so colour is never the only cue. "Due", not "review": the glossary keeps Review for the act of answering.
- Nothing due: "All caught up" with "Next cards tomorrow at 04:00" or "Next card in 8 min" (from the learn-ahead queue); the bar is full in the studied tone.
- No Cards ever studied today and nothing due: the strip hides; the list starts at the top.
- Accessibility: one element, label "36 cards left, about 14 minutes. 12 new, 4 learning, 20 due. 9 studied."

Height: 88 pt at default text size, 30% of the old card.

### 5.2 Study action

The one primary button of the app.

| | iOS | Android |
| --- | --- | --- |
| Container | iPhone, iOS 26.1 and later: the tab bar accessory (Liquid Glass, system), on every tab. iOS 26.0, where the accessory cannot be hidden, and iPad: a glass capsule floating above the Deck list (`safeAreaInset(edge: .bottom)`), on Decks only | `ExtendedFloatingActionButton`, `accent` container, bottom end |
| Expanded | "▶ Study" with the Deck it starts with on a second line, + "36 cards · 14 min". VoiceOver: "Study, 36 cards, about 14 minutes, starts with {Deck}" | "▶ Study 36" |
| Compact | Inline placement (tab bar minimized): "▶ 36" | Collapsed FAB: ▶ icon, label in `contentDescription` |
| Nothing due, or no Decks | Accessory off (`isEnabled: false`); floating button hidden | FAB hidden |
| Shortcuts | Context menu: Study {current Deck}, Custom Study | None by touch: `ExtendedFloatingActionButton` has no long press, and a hidden gesture would be the only way to reach them. Study {Deck} is a tap on the row; Custom Study is in the row menu and on the Finished screen. TalkBack gets both as custom actions |
| During sync | The accessory shows the sync strip instead: progress, status and Cancel; on failure the reason and Retry. This is 0.4.2's strip, unchanged and on every tab. Study comes back when the strip hides. On 26.0 and iPad the strip keeps its 0.4.2 place | Progress indicator in the top app bar; the FAB stays |

On iOS the accessory already belongs to sync: `Hayaki-iOS/docs/specs/ios-ui-redesign.md` moved Add Note out of it and shows it only while a sync runs (`SyncAccessoryView.swift`). This spec gives the idle accessory to Study and keeps every sync behaviour. It supersedes that rule ([decision 3](#10-decisions-for-the-owner)).

### 5.3 Deck row

- Leading slot: rotating disclosure chevron for Decks with children, a 24 pt glyph in a 44 pt wide hit area; empty otherwise. On iOS the slot is 28 pt wide, and there is none while no Deck has children; the hit area stays 44 pt. Children indent 16 pt per level.
- Name: `body`, up to three lines, never truncated to one line. Filtered Decks add a funnel glyph after the name.
- Current Deck: accent bookmark glyph, on iOS after the name in every row, on Android in the leading slot of leaf Decks or after the name of parent Decks, plus semibold weight. Label adds "current Deck".
- Counts: three tabular columns, New / Learning / Due, on iOS as wide as the heading and the longest count need and at least 28 pt, on Android 48 dp wide so the localized headings fit, in signal colours, no pills. Zero shows "0" in `ink-3` (4.84:1, so it still passes AA) so columns stay readable. Column headers ("New Learn Due", the headings of Anki's desktop Deck list, localized) stick to the top of the list.
- Done for today: the three columns are replaced by a neutral check and "Done" in `ink-2`.
- Row height ≥ 52 pt; at large text sizes the counts move under the name. On iOS they also do where the name does not fit beside them and would have less than 112 pt (growing with the text size); they stay in their columns.
- iOS: `List` inset grouped. Android: segmented list (2 dp gaps, 20 dp outer corners).
- Swipe and long press keep every action of today's menus. On both: Deck Options, Rename, Delete, Export, Custom Study, Create Subdeck, Reminders, and Rebuild and Empty for Filtered Decks. Android also: Unbury, Create Shortcut, Browse Cards, Edit Description, Add. iOS also: Move.

### 5.4 Study bar (top of the study screen)

- Close (←/✕) at leading. Trailing: Undo, then More (⋯). iOS has Undo there today; Android gains it. Undo is enabled whenever there is something to undo, so it stays after the chip has gone.
- Centre, line 1: Deck name (`secondary`, semibold) and the remaining time in `ink-3` ("N3 語彙 · 9 min"). Line 2: the counts with their words, "8 new · 1 learning · 12 due": numbers in signal colours, words in `ink-3`, the current queue underlined. The words come from the Engine's existing translations of New, Learning and Due. When the bar is too narrow (large text, a long Deck name) the words drop and the numbers stay. VoiceOver/TalkBack always read "8 new, 1 learning, 12 due, current: due, about 9 minutes." On iOS the time is in hours and minutes from 60 minutes on, as in the Today strip ("2 hr 37 min", spoken "about 2 hours, 37 minutes"), and until it is known both the line and VoiceOver leave it out.
- Undo chip: after a Rating the counts line briefly gives way to "↶ Good · 3d": arrow and interval in `ink-2`, Rating name in its signal colour, on the opaque Rating tint (§4.3). 180 ms in, 1.6 s hold, 220 ms out. Tapping it undoes. Label "Undo Good, next review in 3 days". It replaces both the iOS toast and the Android `AnswerFeedbackView` centre icon.
- Messages that used to cover the Card (leech warning, template `showToast`, "Card buried") use the same slot for 2.5 s, longer for leech (until the next answer).
- Progress line, 2 pt, under the bar: studied ÷ (studied + remaining) for this session.
- The existing "Show feedback" setting keeps working and now controls the chip.

### 5.5 Answer area

- Question side: "Show Answer" full width, 56 pt, accent fill, centred label. Disabled (and labelled "Loading") until the Card has rendered; this fixes the blank first Card on iOS.
- Answer side: four Rating buttons in one row, 64 pt tall: interval above (`caption`, tabular, `ink-2`), Rating name below (`body` semibold, signal colour), on the opaque Rating tint (§4.3), not `.glass`. Good, the most used, carries a 1.5 pt border in its signal colour.
- At AX3 and above (iOS) or 175% font (Android) the row becomes a 2 × 2 grid.
- Fixed answer-area height (kept from 0.4.2), so the Card never jumps.
- The canvas behind the Card follows the Theme canvas on both platforms; Card Content keeps its own template background.

### 5.6 Finished

See [§6.3](#63-finished).

### 5.7 Lists and settings rows

Monochrome icon, title, optional value at trailing in `ink-2`, chevron. Toggles at trailing. One line wherever possible; explanations go in the group footer, not under every row. At iOS's accessibility sizes the value stands under the title, the icon stops growing at the largest standard size, and a title too wide to stand beside it goes under it.

On iOS a number chosen on a slider (Reviewer) takes two lines: title and value, then the slider over the width of the row between minus and plus of 44 pt, which go to the next step. A stored value between two steps stays until the learner changes it. Card Zoom and Answer Button Size show their effect under the slider.

## 6. Screens

The prototype draws 6.1 to 6.8 for both platforms in light, and Decks and the answer side in dark too. The Android Stats screen also shows the Anki Page treatment from 6.10. Sync, the other Anki Pages and large screens are specified here only. The prototype is English, left to right, at the default text size. Chinese, Japanese, RTL and 200% / AX5 layouts follow §7 and are checked in each phase's captures.

### 6.1 Decks

Order from the top:

1. Bar: title "Decks" (large title collapsing on scroll); trailing: Sync (only with an account; status dot when unsynced changes exist), `+` Add Note, `⋯` overflow with every item of today's menu: Create Deck, Create Filtered Deck, Get Shared Decks, Import, Export; iOS also Text Import and Text Export; Android also Search Decks, Undo, Check Database, Check Media, Empty Cards and Note Types.
2. Today strip ([§5.1](#51-today-strip)).
3. Column headers, sticky.
4. Deck list.
5. Study action, floating ([§5.2](#52-study-action)).

The date subtitle is removed; the Today strip carries "today". In the prototype the first Deck row starts at 31% of the height on iOS (390 × 844; 57% in 0.4.2) and 22% on Android (412 × 915; 35% in 0.4.2).

### 6.2 Study

Study bar ([§5.4](#54-study-bar-top-of-the-study-screen)), Card, answer area ([§5.5](#55-answer-area)). Nothing else is drawn over the Card, ever. Gestures, keyboard and controller bindings, the Card frame setting and the bar position setting (top / bottom / none on Android) are unchanged.

### 6.3 Finished

Shown when the session's Deck has nothing left.

1. Neutral check glyph, headline "{Deck} is done for today".
2. When next: "Next card in 8 min" (learning Cards pending) or "New day starts at 04:00" (rollover hour from preferences).
3. Session summary in one surface: Cards studied, time, % answered Good or Easy, and a thin bar of Again/Hard/Good/Easy shares. At iOS's accessibility sizes the three figures stand one per row.
4. Primary button: "Continue with {next Deck} · 4" when another Deck in list order has Cards due; else "Back to Decks". On iOS it is pinned at the bottom in the place, height and margins of Show Answer (§5.5), on the opaque canvas, and the list scrolls clear of it: "Continue" over the Deck name on a line of its own, cut in its middle when long, with the count always whole at trailing (at accessibility sizes the count sits beside "Continue" so the Deck name gets the full width below and "Continue" never truncates); VoiceOver reads "Continue with {next Deck}". It takes no tap or Return in the first 400 ms after it appears, nor after the next Deck is found or changes, so a press meant for the last Card cannot press it.
5. Secondary actions as a list: Custom Study, Deck Options, and when relevant Unbury ("3 buried Cards"), Rebuild and Empty for Filtered Decks.
6. Deck description, if any, collapsed under "About this Deck".

Variants: daily limit reached ("New card limit reached · 20 of 20", with Custom Study first), learning later (the timer counts down and offers Study Now when it hits zero), buried only.

The gear in the bar is removed; Deck Options is in the list.

### 6.4 Browse

1. Bar actions as today: iOS keeps `+` (Add Note) and `⋯` (Columns, Filters, Saved Searches, Select).
2. Search field (system search bar on iOS, `SearchBar` on Android), with recent searches when empty.
3. Chip row, scrollable: Cards | Notes (segmented), Deck ▾, Due today, New, Learning, Flagged, Suspended, Added today. The sort order is not a chip: it is a menu in the row below, beside the number of Cards. Each chip writes Anki search syntax the user can see in the field.
4. Rows of 64 pt / 2 lines: Flag stripe at leading (4 pt, Flag colour), sort field (`body`, up to 2 lines, 3 at accessibility sizes), and a second line "answer preview · Deck" in `ink-2`, with the last part of the Deck name, or "Parent › Leaf" where names repeat; the Deck is left out while the list is of that very Deck; trailing: relative due label ("in 3d", "Today", "New", "Suspended") coloured by queue.
5. While selecting, a bar at the bottom has Suspend, Flag, Move and Delete, and a menu for the rest. A row swipes to Suspend and Delete on one side and to the last chosen Flag on the other, and its menu has all three. Card Info and the column chooser are unchanged. A search without results offers Clear Filters and Search All Decks.

"Card Type: Card 1" in rows becomes the Card Template name only where Cards of several templates are shown. Dates use relative or locale formats, never ISO.

### 6.5 Add Note

iOS adopts the Android anatomy, one card per field with its tools inside it, instead of three utility rows after every field (I11):

1. Bar: Close, title "Add", trailing "Add" (accent, disabled until the first field has text).
2. Chips: Note Type ▾ and Deck ▾.
3. Field cards: field name (`caption`), editor with a 3-line minimum, trailing pin (sticky field) and paperclip (attach: Image, Camera, Drawing, Record Audio, Audio File, Video File; plus Image Occlusion on Image Occlusion Note Types).
4. Tags row, Cards row ("Card 1, Card 2"; opens Card Template preview).
5. Formatting bar appears above the keyboard only while a field has focus.
6. After Add: inline banner "Added to {Deck} · Undo" for 4 s; fields clear except pinned ones.

### 6.6 Stats

Native on iOS. On Android, Stats is an Anki Page and gets Harmonisation only: Theme colours, type, and the native scope chip above it. Items 2–5 are iOS only; Android's page keeps Anki's content and order. Stats is the one main screen where the two platforms show different information, as in 0.4.2.

1. Scope chip: "All Decks" by default; tap to choose a Deck or enter a search (iOS's existing search scope).
2. Today tiles: Reviews, Time, Correct %, Days studied (last 30 days, "18 of 30"). No streak, per DESIGN.md ([decision 2](#10-decisions-for-the-owner)).
3. Period control (1 month, 3 months, 1 year, Deck life) pinned below the navigation bar above the charts it affects, below Today.
4. Charts, all of today's in today's order: Future Due (starts at Today, with Overdue summed into one bar before it, average over coming days, and Overdue listed as its own row), Calendar (five quantile-based levels, Less…More legend, compact year stepper in the header when more than one year exists), Reviews (legend shows only series with reviews; Days Studied row removed; Average on Days Studied shown only when it differs from the period average), Card Counts (quiet zeros in `ink-3` without a percentage, dots at 30%), Intervals, Ease/Difficulty (one-line summary when every card falls in a single bin), True Retention (compact Young | Mature | All table with expandable review counts, falling back to stacked blocks at accessibility sizes), Hourly (two aligned plots: Correct % over Reviews, with localized hour labels matching the reading), Buttons, Added. Day axes label both ends ("30 days ago", "Today"); running totals draw a smooth line with a light area fill. Chart-level options (cumulative, include suspended, Show Backlog) move into each chart's `⋯`.
5. Copy fixes: "1 day" / "{n} days" plurals; "About 0 cards" becomes "No cards"; "By kind" sentence becomes a labelled list.

The bar's `⋯` keeps Export PDF. First day of the week moves to More → App → General. Android keeps the Statistics Deck filter and PDF export ([ADR-0007](https://github.com/amemiya02/Hayaki/blob/main/docs/adr/0007-shared-hayaki-product.md)).

### 6.7 More

Same five groups on both platforms. On Android, Settings stops being a separate first level: its pages become More's rows.

1. Account card: profile name, AnkiWeb account or "Not signed in", last sync time, Sync button. Tap → Profiles and Sync settings.
2. **Study**: Reviewer, Reminders, Note Types (Android also keeps Controls here). Reviewer on iOS has what belongs to this device first (Studying, Buttons and Toolbar, Controls, Accessibility, Han characters) and what is stored in the collection last (Whole Collection, Scheduling, RWKV Scheduling), with a footer that says those sync.
3. **Collection**: Import, Export, Backups, Manage Space, Transfer Guide.
4. **App**: Appearance, Accessibility, General, Advanced.
5. **Help**: Help, About. Developer Options as today (Debug builds on iOS, enable switch on Android).

Search field at the top filters all rows using today's keyword indexes (`SettingsTopic` on iOS, `SettingsSearchIndex` on Android).

### 6.8 Welcome and empty collection

Shown on first run and whenever the collection has no Decks. On Android this merges the Welcome screen and the empty Decks screen, so the empty state gains Sync (A10).

1. Icon, "Welcome to Hayaki", one sentence: "Bring your Anki collection, or start a new one."
2. **Sync with AnkiWeb** (primary, accent): signs in and downloads.
3. Import a file: ".colpkg replaces your collection, .apkg adds Decks" in the row subtitle.
4. Get Shared Decks.
5. Create a Deck (replaces Android's "Start with no Decks").
6. Footer links: "Transfer with a file" (Android's existing guide; iOS's Transfer Guide) and "Use a self-hosted sync server" (opens the existing sync server setting).

No FAB, no Study action, no Sync badge until an account exists.

### 6.9 Sync

Status lives in one place per screen: the Decks bar button (idle, syncing with progress ring, error dot) and the More account card. Errors open a sheet with the message and the action (Retry, Sign in, Full sync choice) instead of a toast. On iPhone the sync strip (progress, Cancel, the failure reason and Retry) keeps its 0.4.2 place in the tab bar accessory on every tab, and replaces the Study action while it shows. On iPad it stays at the foot of the sidebar. On the iOS Sync screen, the signed-in section heading reads "Account" for AnkiWeb and "Your Sync Server" only when a self-hosted server is set; after a full download that backed up the previous collection, the status message names the actual Files folder (`Backups` for the original profile, `Profile Backups` for added profiles).

### 6.10 Deck Options and other Anki Pages

On Android, Anki Pages get Harmonisation only: Theme accent for controls inside the page, the app's canvas colour behind the WebView, the native bar above it; content and layout stay Anki's.

On iOS, Deck Options is native: a searchable form whose first page keeps Preset, Daily Limits (showing active "This deck" and "Today only" override numbers), New Cards, Lapses and FSRS, while less-used groups (FSRS Parameters, Display Order, Burying, Audio, Timers, Auto Advance, Easy Days and Advanced) open from summary rows. Numeric rows place their units after the field, and Easy Days uses a 7-column day grid at standard text sizes.

### 6.11 Large screens (Phase 5)

`PRODUCT.md` keeps the drawer and two-pane layouts on Android tablets and defers a bespoke large-screen design. This section is a proposal for when that deferral ends ([decision 8](#10-decisions-for-the-owner)); nothing before Phase 5 depends on it. Until then iPad keeps `.sidebarAdaptable` and the floating Study button (§5.2).

Proposal: Deck list and study in a split view (`NavigationSplitView` on iOS, list-detail on Android with `NavigationRail`), with the Study action as a button in the detail pane header. Not drawn in the prototype.

## 7. Accessibility and localization

### 7.1 Accessibility

- Contrast: [§4.4](#44-contrast-verified). Every new pairing is in the script; CI should run it (Phase 1).
- Targets: 44 pt / 48 dp minimum, including the Undo chip (the chip's tappable area is the whole counts slot), the Deck disclosure (44 pt wide) and every bar button.
- Text size: every screen tested at iOS AX5 and Android 200%. Rules: Deck counts wrap under the name; Rating buttons go 2 × 2; the Today strip keeps three lines and lets the caption wrap; the Study action drops the Deck name first, then "· 14 min", then the count; on iOS the value of a settings row stands under its title, and the Finished figures one per row.
- Colour is never alone: Deck counts have column headers, the study bar's counts have words, and all counts have spoken labels; Ratings have names; the Today bar has the caption; Flags have names in Browse; the accent is never the only mark of a control (§4.1 rule 6).
- Screen readers: the Undo chip announces itself once ("Rated Good. Next review in 3 days. Double-tap to undo.") using `AccessibilityNotification.Announcement` on iOS and a polite `liveRegion` on the chip on Android, as the app already does elsewhere (`announceForAccessibility` is deprecated at API 36, the target SDK). Undo then stays reachable in the study bar.
- Reduce Motion / Remove Animations: [§4.7](#47-space-shape-motion).
- RTL: Android 0.4.2 mirrors correctly (capture). The new components must keep that, and Phase 2 adds RTL captures for them. The Undo arrow mirrors; Rating order follows the platform's existing RTL behaviour (unchanged).

### 7.2 New strings

All three languages ship together. Chinese and Japanese drafts below need the owner's review before merge.

| Key | English | 简体中文 | 日本語 |
| --- | --- | --- | --- |
| `today_cards_left` | {n} cards left | 还剩 {n} 张卡片 | 残り {n} 枚 |
| `today_minutes` | about {m} min | 约 {m} 分钟 | 約 {m} 分 |
| `today_studied` | {n} studied | 已学 {n} 张 | {n} 枚学習済み |
| `today_caught_up` | All caught up | 今天的卡片都学完了 | 今日の分は完了 |
| `today_next_tomorrow` | Next cards tomorrow at {time} | 下一批卡片明天 {time} 到期 | 次のカードは明日 {time} |
| `study_action` | Study | 学习 | 学習 |
| `study_action_detail` | {n} cards · {m} min | {n} 张 · {m} 分钟 | {n} 枚 · {m} 分 |
| `study_deck` | Study {deck} | 学习「{deck}」 | 「{deck}」を学習 |
| `finished_title` | {deck} is done for today | 「{deck}」今天已完成 | 「{deck}」は今日の分が完了 |
| `finished_continue` | Continue with {deck} | 继续学习「{deck}」 | 「{deck}」へ進む |
| `finished_continue` on iOS, over the Deck name | Continue | 继续 | 続ける |
| `finished_back` | Back to Decks | 返回牌组 | デッキ一覧に戻る |
| `reviewer_buttons_toolbar` (iOS) | Buttons and Toolbar | 按钮和工具栏 | ボタンとツールバー |
| `reviewer_whole_collection` (iOS) | Whole Collection | 整个集合 | コレクション全体 |
| `reviewer_sample_text` (iOS) | Sample Text | 示例文字 | 見本の文字 |
| `next_card_in` | Next card in {t} | 下一张卡片 {t} 后到期 | 次のカードは {t} 後 |
| `new_day_at` | New day starts at {time} | 新的一天从 {time} 开始 | 新しい日は {time} に始まります |
| `undo_rating` | Undo {rating} | 撤销「{rating}」 | 「{rating}」を取り消す |
| `undo_rating_a11y` | Rated {rating}. Next review in {t}. Double-tap to undo. | 已评为「{rating}」。{t} 后复习。轻点两下撤销。 | 「{rating}」で評価しました。次の復習は {t} 後。ダブルタップで取り消し。 |
| `welcome_title` | Welcome to Hayaki | 欢迎使用 Hayaki | Hayaki へようこそ |
| `welcome_body` | Bring your Anki collection, or start a new one. | 导入你的 Anki 收藏，或新建一个。 | Anki のコレクションを持ち込むか、新しく始めましょう。 |
| `added_to_deck` | Added to {deck} | 已添加到「{deck}」 | 「{deck}」に追加しました |
| `stats_days_studied` | Days studied | 学习天数 | 学習日数 |

"Sync with AnkiWeb" and "Transfer with a file" reuse the existing strings (`paper_welcome_sync` and `paper_sync_from_ankiweb` on Android). Plurals use ICU / `.stringsdict` / `<plurals>` (English "1 card", "2 cards"); Chinese and Japanese have one form. Rating names, Deck, Card, Note and Custom Study come from the Engine's existing translations, never re-translated.

Shared Anki state and action terms stay uniform across every iOS string catalog (enforced by `TerminologyCatalogTests`):

- **简体中文**: Bury = 搁置, Unbury = 取消搁置, Buried = 已搁置; Suspend = 暂停; Mature = 已熟练, Young = 欠熟练; New count/queue = 未学习 ("New Cards" stays 新卡片).
- **日本語**: Suspend = 休止, Suspended = 休止中, Unsuspend = 休止を解除; Bury / Buried = 今日の学習から除外, Unbury = 今日の学習に戻す (Deck Options sibling burying keeps the Engine's 出題を分ける / 同じ日に表示しない); Mature = 定着, Young = 定着前; New = 新規.

## 8. Platform implementation notes

### 8.1 iOS (SwiftUI, iOS 26)

Root. `.sidebarAdaptable` stays, and More uses the plain `ellipsis`: the tab bar draws symbols in their fill variant, so `ellipsis.circle` became the heavy black circle of I13.

```swift
TabView(selection: $section) {
    Tab("Decks", systemImage: "rectangle.stack", value: AppSection.decks) { DecksRoot() }
    Tab("Browse", systemImage: "magnifyingglass", value: AppSection.browse) { BrowseRoot() }
    Tab("Stats", systemImage: "chart.bar", value: AppSection.statistics) { StatsRoot() }
    Tab("More", systemImage: "ellipsis", value: AppSection.more) { MoreRoot() }
}
.tabViewStyle(.sidebarAdaptable)
.tabBarMinimizeBehavior(.onScrollDown)
.syncProgressAccessory(sync, idle: today)   // 0.4.2's modifier, now with an idle state
```

The accessory has one owner, `SyncAccessoryModifier` in `SyncFeature`, which already wraps `tabViewBottomAccessory(isEnabled:)` for iOS 26.1 and later and keeps the 26.0 and iPad fallbacks. The change is what it shows when no sync runs:

```swift
// SyncAccessoryModifier.body: `accessory` is the sync strip's state, nil when no sync is running.
content
    .bottomAccessory(isEnabled: !inSidebar && (accessory != nil || today.remaining > 0)) {
        if accessory != nil {
            strip                                   // unchanged: progress, Cancel, Retry
        } else {
            StudyAccessory(summary: today)
        }
    }
```

Where that accessory is not used (iOS 26.0, iPad), Decks shows the same control floating above its list:

```swift
struct FloatingStudyButton: ViewModifier {
    let summary: TodaySummary
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var accessoryUnavailable: Bool {
        if #available(iOS 26.1, *) {
            return sizeClass == .regular
        }
        return true
    }

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom) {
            if accessoryUnavailable, summary.remaining > 0 {
                StudyAccessory(summary: summary)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(16)
            }
        }
    }
}

struct StudyAccessory: View {
    let summary: TodaySummary   // only shown while summary.remaining > 0
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        Button(action: summary.study) {
            if placement == .inline {
                Label("\(summary.remaining)", systemImage: "play.fill")
                    .monospacedDigit()
            } else {
                HStack {
                    Label("Study", systemImage: "play.fill").fontWeight(.semibold)
                    Spacer()
                    Text("\(summary.remaining) cards · \(summary.minutes) min")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contextMenu {
            Button("Study \(summary.currentDeckName)", action: summary.studyCurrentDeck)
            Button("Custom Study", action: summary.customStudy)
        }
    }
}
```

Undo chip:

```swift
struct UndoFeedbackChip: View {
    let feedback: RatingFeedback   // rating, interval text
    let undo: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: undo) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward")
                    .foregroundStyle(.secondary)
                Text(feedback.rating.title)
                    .fontWeight(.semibold)
                    .foregroundStyle(feedback.rating.signal)
                Text(feedback.interval)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(feedback.rating.tint, in: .capsule)   // opaque token, §4.3
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Undo \(feedback.rating.title)"))
        .accessibilityHint(Text("Next review in \(feedback.interval)"))
        .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
    }
}
```

The parent owns the timer and wraps insertion and removal in `withAnimation(reduceMotion ? nil : .snappy(duration: 0.18))`. `SemanticColor` in `HayakiTheme.swift` switches from system `.red/.orange/.green/.blue` to the §4.3 values (asset catalog colours with light and dark variants). `hayakiNumeric` becomes `.monospacedDigit()` without `.rounded`.

### 8.2 Android (Compose, Material 3)

Tokens: one `HayakiSignals` object provided through a `CompositionLocal`, separate from `MaterialTheme.colorScheme`, so a Theme can never override a signal.

```kotlin
@Immutable
data class HayakiSignals(
    val new: Color, val learning: Color, val due: Color, val hard: Color,
    // Opaque: each signal composited once over surface-2 (§4.3), so contrast holds on any background.
    val newTint: Color, val learningTint: Color, val dueTint: Color, val hardTint: Color,
)

val LocalHayakiSignals = staticCompositionLocalOf { LightSignals }

val LightSignals = HayakiSignals(
    new = Color(0xFF1F5BC4), learning = Color(0xFFB3261E), due = Color(0xFF1B6E3A), hard = Color(0xFF7A5900),
    newTint = Color(0xFFD5DEED), learningTint = Color(0xFFE4D9DD), dueTint = Color(0xFFD4E0E0), hardTint = Color(0xFFDEDEDA),
)
val DarkSignals = HayakiSignals(
    new = Color(0xFFA8C7FA), learning = Color(0xFFF2B8B5), due = Color(0xFF8BD8A0), hard = Color(0xFFF0C36D),
    newTint = Color(0xFF353E4F), learningTint = Color(0xFF3F3C45), dueTint = Color(0xFF314142), hardTint = Color(0xFF3F3E3B),
)
// BlackSignals: same signals; tints #2D3440, #373237, #293634, #37332C.
```

Study action:

```kotlin
val listState = rememberLazyListState()
val expanded by remember { derivedStateOf { listState.firstVisibleItemIndex == 0 } }

if (today.remaining > 0) {
    ExtendedFloatingActionButton(
        onClick = onStudy,
        expanded = expanded,
        icon = { Icon(painterResource(R.drawable.symbol_play_arrow), contentDescription = null) },
        text = { Text(pluralStringResource(R.plurals.study_action_count, today.remaining, today.remaining)) },
        modifier = Modifier.semantics {
            customActions = listOf(
                CustomAccessibilityAction(studyCurrentDeckLabel) { onStudyCurrentDeck(); true },
                CustomAccessibilityAction(customStudyLabel) { onCustomStudy(); true },
            )
        },
    )
}
```

The custom actions are for TalkBack only; sighted users reach Study {Deck} and Custom Study from the Deck row (§5.2). `+` moves to `TopAppBar(actions = { IconButton(onClick = onAddNote) { … } })`. `AnswerFeedbackView` is retired in favour of an `UndoFeedbackChip` composable in `StudyBar.kt`, with `Modifier.semantics { liveRegion = LiveRegionMode.Polite }` so TalkBack reads it once. The default palette is generated as today: iOS `Theme.swift` is the source (Android [ADR-0007](https://github.com/amemiya02/Hayaki/blob/main/docs/adr/0007-shared-hayaki-product.md)), then `generate_colors.py` writes the Android resources.

## 9. Migration plan

Each phase ships on its own and leaves the app consistent.

| Phase | Scope | Fixes |
| --- | --- | --- |
| 0 · P0 fixes | Show Answer disabled until the Card renders (iOS); feedback moved off the Card on both (chip, §5.4); Rating colours (§4.3); "1 days" plural; Sync badge hidden without an account | S5, I1, I2, I5, I9 (plural) |
| 1 · Foundations | New default Theme and the ten Theme accents of §4.5 via the iOS manifest and `generate_colors.py`; signal and opaque tint tokens split from Theme; colour rules 1–6; contrast script in CI for all ten Themes; monochrome icons and the plain `ellipsis` tab symbol; DESIGN.md rewritten for both repos; the ADR-0006 amendment | S1, S2, S7, A7, I13 |
| 2 · Core Loop | Today strip; Study action (iOS accessory shared with the sync strip, floating button on 26.0 and iPad); Deck row; `+` = Add Note and the overflow; study bar with chip, Undo and labelled counts; Finished with Continue | S3, S4, A1, A2, A4, A5, A8, A9, A11, I4, I7 |
| 3 · Browse and Add Note | Browse chips and rows; iOS Add Note on the Android anatomy | I8, I11 |
| 4 · Stats, More, Welcome | Stats scope and tiles; unified More; Welcome with Sync first, merged with Android's empty Decks screen; launch time measured on a release build on a device, and only if the white screen is confirmed, the collection opens off the main thread behind the Decks shell | S6, I6, I9, I10, A10, I12 |
| 5 · Large screens | Split views, Navigation Rail | A6 |

Every phase updates the Roborazzi baselines (Android) and the XCUITest screenshot set (iOS) in the same change, light and dark, EN/zh/ja, RTL, 100% and 200%/AX5.

## 10. Decisions for the owner

1. **Default Theme.** The `hayaki` Theme id keeps its stored value but changes from teal to the icon's slate ink. Teal stays available as Midnight, now a deep teal (#024F56 light, #C2F3F5 dark, §4.5). The old values cannot come back as an eleventh Theme: #2C776E and #7ED6CA sit 0.078 and 0.059 from Due green, the S2 collision.
2. **Days studied instead of a streak** in Stats tiles. Keeps DESIGN.md's no-gamification rule while still showing consistency.
3. **The iPhone tab bar accessory carries Study as well as sync.** `Hayaki-iOS/docs/specs/ios-ui-redesign.md` emptied the accessory except during a sync. This spec puts the Study action there whenever no sync runs, on every tab, from iOS 26.1, and every sync behaviour stays. The alternative is Decks only, a floating button as on 26.0 and iPad, which leaves the accessory empty on Browse, Stats and More. Recommendation: every tab; studying from Browse or Stats is one tap. Either way, record it as superseding that part of ios-ui-redesign.md.
4. **Android `+` moves from FAB to the top app bar.** The FAB becomes Study. People used to the FAB menu find Add in the bar and the rest in the overflow.
5. **More naming.** Android's separate Settings level goes away; the groups become More's rows. "Settings" stays as a word in search keywords.
6. **Chinese and Japanese strings** in §7.2 need a native review.
7. **Amend iOS ADR-0006.** [ADR-0006](../../docs/adr/0006-ios-native-visual-design.md) and `ios-ui-redesign.md` fix several visuals this spec changes:
   - system semantic colours for signals, which fail AA on white (§4.4)
   - SF Rounded numerals (§4.6)
   - Filtered Decks in the accent and a green completion check (§4.1 rules 2–4)
   - the tinted capsule on the active queue and the 3 pt gradient progress bar (§5.4)
   - `.glass` Rating buttons, where contrast cannot hold over glass (§4.3)

   Phase 0 needs the colour change and Phase 1 the rest. One amendment listing all of them, and ios-ui-redesign.md marked as superseded where it differs, keeps the documents true (S7).
8. **Large screens.** `PRODUCT.md` keeps the drawer and two-pane layouts on Android tablets and defers a bespoke large-screen design. §6.11 and Phase 5 wait for that to change.
9. **Quieter Themes.** Every Theme's accent moves to a deep ink of its hue in light mode and a tinted paper in dark mode (§4.5). Someone who chose Matcha or Amber for its bright colour will see a quieter one. The bright values cannot share a screen with Anki's signals without the S2 collision.

## 11. Audit traceability

| Finding | Where the redesign answers it |
| --- | --- |
| S1 accent ≠ icon | §4.2 |
| S2 colour means two things | §4.1 rules, §4.2, §4.3, §4.5 |
| S3 home buries Decks and the action | §5.1, §5.2, §6.1 |
| S4 loop stops after one Deck | §6.3 |
| S5 feedback covers the Card | §5.4 |
| S6 platform drift | §3.3, §6.7, §6.8 |
| S7 docs contradict | Phase 1 |
| I1 Rating contrast | §4.3, §4.4 |
| I2 first Card blank | §5.5 |
| I3 canvas mismatch | Withdrawn, part of I2 |
| I4 trailing chevron | §5.3 |
| I5 Sync badge without account | §6.9 |
| I6 empty state lacks Sync | §6.8 |
| I7 Finished gear and toast | §6.3 |
| I8 Browse rows | §6.4 |
| I9 Stats | §6.6 |
| I10 More | §6.7 |
| I11 Add Note | §6.5 |
| I12 launch screen | Phase 4: measure on a release build first, then open the collection off the main thread if needed |
| I13 More icon | §8.1 (`ellipsis`), §4.8 |
| A1, A2 | §5.1, §5.2 |
| A3 | §5.4 |
| A4 | §6.3 |
| A5 | §5.4 (counts with words) |
| A6 | §6.11 |
| A7 | Phase 1 |
| A8 nothing-due card | §5.1 |
| A9 200% card | §5.1, §7.1 |
| A10 empty state | §6.8 |
| A11 blank zeros, mint vs green | §5.3, §4.2 |
