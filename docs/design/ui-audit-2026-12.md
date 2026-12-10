# UI/UX audit: Lineup on iPhone, Mac and the web

**Status: an audit, nothing here is changed yet.** Done on 2026-12-10 for
[#173](https://github.com/robinalexandre/lineup/issues/173) ("audit the app to improve the
UI/UX of the 3 apps, which should already be similar"). Each finding names the file and line
it comes from, so it can be checked and turned into an issue. The fixes are proposals; the
spec questions in [Decisions to take](#decisions-to-take) need an answer before code moves.

## How it was done

Four design skills audited the same code and the same screenshots, independently, then the
findings were merged. A finding raised by two or more of them is more likely real and
ranks first.

| Skill | What it looks for | Source |
|---|---|---|
| **apple-design** | Apple's Human Interface Guidelines: accessibility, platform conventions on iOS and macOS, contrast computed from the token values | [dickwu/apple-design-skill](https://github.com/dickwu/apple-design-skill), the skill #173 names |
| **Emil Kowalski's skills** | Motion, gestures, interruptibility, a web app that feels native on a phone, layout shift, worst-case content | [emilkowalski/skills](https://github.com/emilkowalski/skills): `review-animations`, `improve-animations`, `mobile-native`, `interrupt-ui`, `gestures`, `fix-layout-shift`, `break-ui`, `emil-design-eng` |
| **impeccable** (v4.10) | Heuristic critique (Nielsen, scored), technical audit (a11y, responsive, states), a mechanical detector, a quality floor | impeccable `critique`, `audit`, `audit.native`, `detect` |
| **frontend-design** | Visual identity, typography as personality, the tells of a templated design, structure as information, UX writing | [anthropics/skills › frontend-design](https://github.com/anthropics/skills/tree/main/skills/frontend-design), run after the other three with their merged result in hand |
| Cross-platform pass | Navigation, information architecture, tokens and components compared between the three apps | by hand |

The reference is [apple/DESIGN.md](../../apple/DESIGN.md) (mode **Operate**), which the web
app's [tokens.css](../../web/lineup/src/design/tokens.css) follows.

**Evidence and its limits.** Rechecked on `main` at `257255a` (#234): the findings below
still hold there. Since the first pass, `main` added the iPad (the iPhone app with a sidebar),
a two-column Mac split view and a house for the iPhone's Perso tab; none of them changes a
finding, and U58 is updated for the tab.


- **Web.** 210 screenshots of the built app against the hub's fixtures
  (`npm run build && npm run screenshots`), light and dark, at 1280 and 390/420 px. They
  are static, so interaction findings come from the code.
- **Native.** No Xcode on the machine that ran the audit, so no screen was rendered.
  Native findings come from the SwiftUI code and the iPhone images in `docs/images/`,
  which are out of date (U27).
- **Not tested.** VoiceOver order, Full Keyboard Access, the largest accessibility text
  sizes, iPhone Duo poses, and the PWA on a real iPhone or Android phone. Findings that
  need a device say so.

## Summary

The native apps are careful work:

- system text styles everywhere, so Dynamic Type works;
- colours as tokens in four variants (light, dark, and both with increased contrast);
- 44 pt hit areas applied throughout (`hubTouchTarget()`, 37 call sites);
- system tab bar, sidebar and sheets;
- Reduce Motion designed into the motion vocabulary (`HubMotion`).

What they need is mostly convention work on the Mac and closing gaps between DESIGN.md and
the code.

**The web app is where #173 bites, and most of it comes from one choice.** It takes the
**Mac column of DESIGN §12.2 at every width**. On a phone this means:

- body text at 14 px instead of 17;
- 32 px controls and a 26 px segmented control instead of 44;
- fields that make iOS zoom the page;
- a sidebar hidden in a drawer, where the iPhone has five tabs at the bottom;
- no press feedback;
- safe areas handled only in the chat composer.

The installed PWA therefore reads as "a desktop site in a phone", not as the same app as on
the iPhone. Fixing the phone layout as a whole (a phone column of tokens, a bottom bar,
touch sizing) closes about a third of the findings below.

The second cluster is **contrast**. The light secondary text (`rgba(60,60,67,0.6)`, copied
from Apple's system colour) measures 3.2–3.4:1 at 11–12 px. Tertiary is used for real text
at 1.7:1. White text on the tint fails in dark mode on the web, and in dark mode with
increased contrast on all three apps.

The third is **identity**. Two web bugs cancel the identity DESIGN.md asks for:

- the base CSS loads after the feature CSS, so the stepper's 60 px teal buttons render as 32 px grey ones (U49);
- the Perso warmth never reaches most browsers: the orange wash is never drawn, and the rounded face exists
  only in Safari (U50).

The copy also drifts: one feature carries up to four names, and *vous* and *tu* appear on the same screen
(U55, U56).

Scores from impeccable's heuristic critique (out of 40): **web 29, iOS 29, macOS 30**
(Good). Settings on the web is the weakest surface at 25. The web loses most on
"consistency and standards" (2/4), which is the parity #173 asks for.

## Findings

Severity: **Critical** blocks a user or breaks an accessibility floor; **High** is clearly
wrong and seen often; **Medium** is worth a fix in this round; **Low** is polish. Sources:
`A` apple-design, `E` Emil, `I` impeccable, `X` cross-platform pass. The full per-skill
reports, with every line reference, are in [the appendix](#appendix-the-three-reports).

### 1. The web on a phone (the root cause)

| # | Finding | Sev. | Seen by | Evidence | Fix |
|---|---|---|---|---|---|
| U1 | **Desktop type scale at phone width, in fixed px.** Body 14, subheadline 12, footnote and caption 11 at every width. It ignores the browser's text size and iOS Text Size. A badge is at 10 px, under the 11 px floor | High | A6 · I8 · X3 | `tokens.css:62-69`; `sport.css:340`; compare `today-light-420.png` with `docs/images/iphone-01-today.webp` | Tokens in `rem`. Below 760 px or under `pointer: coarse`, use the **iOS column** of §12.2 (17/15/13/12) |
| U2 | **Touch targets of 26–32 px.** `--touch-target: 32px`, drawer rows 30 px, an 18 px reminder checkbox, 4 px between toolbar icons, a 26 px scope picker | Critical | A4 · A5 · E7 · I5 · X4 | `tokens.css:101`; `components.css:209-218`; `shell.css:52,143`; `reminders.css:100-120` | `@media (pointer: coarse) { --touch-target: 44px }`; rows and segmented items ≥ 44 px; gaps of 8–12 px |
| U3 | **Fields at 14 px make iOS Safari zoom on every focus**, including the chat composer | High | E3 · I6 | `base.css:45-50` (`font: inherit`), `chat.css:636`, `dialog.css:97` | Fields ≥ 16 px under `pointer: coarse` (comes free with U1) |
| U4 | **Navigation differs from the iPhone.** About 20 places behind a top-left drawer, against five bottom tabs on the iPhone. There is no "+" compose menu at any width. Undocumented | High | A19 · I7 · X1 | `Shell.tsx:48,109-163`; `RootTabView.swift:18-54` | Below 760 px, a bottom bar with the iPhone's five places (Aujourd'hui, assistant, Pro, Perso, Recherche), the hubs as list pages, and a "+" in the toolbar at every width |
| U5 | **The closed drawer is only slid off-screen.** Its ~21 links stay in the Tab order and the VoiceOver tree. No Escape, and focus does not move into it | High | A7 · I4 | `shell.css:171-182`; `Shell.tsx` has no `inert` and no Escape (`Dialog.tsx` does this well) | `inert` when closed; focus the active item on open; Escape and the scrim close it and return focus to the toggle. Moot if U4 removes the drawer |
| U6 | **The scope picker (Tout / Pro / Perso) takes a second toolbar row on every phone screen**, Perso-only ones included. DESIGN §2.2 puts it on Aujourd'hui and Recherche only | Medium | A20 · I23 | `shell.css:189-211`; `meals-light-420.png`, `chat-light-420.png` | Show it only where the scope changes the content |
| U7 | **No press feedback; hover sticks after a tap.** 0 `:active` rules against 72 `:hover` rules, none gated to devices with a real pointer. Tap flash and long-press text selection are left at the browser's default | High | E1 · E2 · E4 | `grep -c ':active'` gives 0; `base.css:151-183` | `:active` (opacity or `scale(.97)`, 100 ms) on controls; hover inside `@media (hover: hover) and (pointer: fine)`; `-webkit-tap-highlight-color: transparent`; `user-select: none` on controls |
| U8 | **Safe areas ignored.** `viewport-fit=cover`, but `env(safe-area-inset-*)` is used once (chat composer). The toast, runner, stepper, photo viewer and drawer can sit under the home indicator or the notch in landscape | High | A25 · E6 | `index.html:5`; `chat.css:620` only | Pad the toolbar, drawer, toasts and full-screen views with `env(safe-area-inset-*)`, then check on a device |
| U9 | **One indigo `theme-color` for both appearances**, so the status bar never matches the toolbar | Low | A28 · E5 | `index.html:7` | Two `<meta name="theme-color" media="(prefers-color-scheme: …)">` with the toolbar colours |
| U10 | **Scrolling chains to the page.** Pull-to-refresh can reload the installed app on Android | Low | E33 | `overscroll-behavior` only at `chat.css:158` | `overscroll-behavior: contain` on the app's scrollers |
| U11 | **The drawer's shadow bleeds a grey band on the left of every phone screen**, and the scrim pops while the drawer slides | Medium | E9 · E10 | `shell.css:171-188`; `sport-light-420.png` | Shadow only when open; scrim fades over the drawer's 200 ms. Moot if U4 removes the drawer |

### 2. Contrast

| # | Finding | Sev. | Seen by | Evidence | Fix |
|---|---|---|---|---|---|
| U12 | **Light secondary text at 3.44 / 3.30 / 3.22:1** on white, grouped and sidebar backgrounds, used for 11–12 px text on every screen. DESIGN §14 promises 4.5:1 | Critical | A1 · I2 | `tokens.css:17` | `rgba(60,60,67,0.76)` gives 5.31 / 4.98 / 4.82:1. Native does the same for section headers already (`HubFonts.swift:51-58`, 5.98:1) |
| U13 | **Tertiary used as readable text at 1.73:1** (light) and **2.48:1** (dark): chat timestamps, hints, the search count, placeholders. Not raised under `prefers-contrast: more` | Critical | A2 · I3 | `chat.css:225,608`; `search.css:54`; `places.css:72`; `dialog.css:123` | Tertiary for glyphs and rules only; secondary (fixed) for meta text; placeholders ≥ 4.5:1; add tertiary to the contrast blocks |
| U14 | **White on the tint fails in dark mode.** On the web it is 3.44:1 (#fff on #7d7aff), because `--tint-contrast` stays white where native `onTint` uses #0E0D24 (5.54:1). **In dark mode with increased contrast all three apps fail at 2.26:1**: native `onTint` goes back to white on #A5A3FF | Critical | A3 · I1 · detector · verified | `tokens.css:128,176`; `onTint.colorset` (dark + high contrast entry = #FFFFFF) | #0E0D24 (or similar) in dark and in dark with increased contrast, on both platforms; a test comparing the two token sets (U31) |
| U15 | **Status glyphs and field outlines below 3:1** (non-text). Pending #FFCC00 is 1.51:1 on white, ok #34C759 is 2.22:1, field border 1.70:1, checkbox ring 1.73:1. The "En cours" rows carry a glyph and no status word | Medium | A9 · A10 | `tokens.css:35,37`; `base.css:197`; `reminders.css:109` | Draw glyphs with the `*Text` tokens in light mode; borders ≥ 3:1; add the run state as a word in the row context (DESIGN §1, principle 3) |
| U16 | **Native secondary text is the system `secondaryLabel` (3.3–3.4:1 in light)**, while DESIGN §14 says all text is ≥ 4.5:1. Increase Contrast fixes it, as Apple allows | Medium | A8 | `HubFonts.swift:70-75`, `ItemRow.swift:273-286` | Decision D1 |

### 3. Motion

| # | Finding | Sev. | Seen by | Evidence | Fix |
|---|---|---|---|---|---|
| U17 | **The web's reduced-motion rule kills everything**, loading spinners included, so users who ask for less motion lose the "loading" signal. Nine features already have their own careful `prefers-reduced-motion` blocks. JS smooth scrolls ignore it | Medium | A27 · E8 · E32 · I12 | `base.css:215-222`; `shell.css:149`; `meals.css:436-448`; `ChatScreen.tsx:70` | Remove the global rule; spinners get an opacity pulse or "…"; smooth scrolls check `matchMedia('(prefers-reduced-motion: reduce)')` |
| U18 | **Native animations skip Reduce Motion.** 30 `withAnimation(HubMotion.spring)` calls bypass `HubMotion.adapted`, plus 38 bare `withAnimation {}` | Medium | E22 | `HubMotion.swift` defines `adapted`; call sites listed in the Emil report | Route every call through `HubMotion.adapted(…, reduceMotion:)`, maybe with a lint |
| U19 | **Bug: `@keyframes timer-wiggle` is defined twice.** The last file bundled wins for both timers and recipes, and neither matches §13.1 (±3°, three cycles), which native implements exactly | High | E11 · verified | `timers.css:66`, `recipes.css:346`; `TimerRow.swift:216` | One keyframe in a shared file, matching §13.1 |
| U20 | **Web runner and stepper motion off spec or dead.** The wash cross-fade never runs (a gradient driven by `--phase` with no `@property`). Beat and breathing are about twice the spec. The stepper replays a keyframe on every key press and always enters from the right | Medium | E12 · E13 · E14 | `runner.css:31-41,231-248`; `CookingStepper.tsx:152`; `recipes.css:444` | `@property --phase`; §13.1 values; direction-aware enter, none on keyboard steps |
| U21 | **Layout properties animated** (`width`, `left`): gauge, runner progress, deploy sweep | Medium | E15 | listed in the Emil report | `transform: scaleX()` / `translateX()` |
| U22 | **One easing for the whole web** (`--ease`, 200 ms), against native's vocabulary (spring 0.35/0.8, rowClear, gaugeFill, reducedFade). The two apps don't move alike | Low | E16 · X6 | `tokens.css:107-108`; `HubMotion.swift` | Port `HubMotion` to CSS tokens (`--ease-out`, `--ease-spring`, durations per use) |
| U23 | **Web dialogs and toasts have no motion; native sheets and toasts do.** The toast timer never pauses on hover, focus or a hidden tab (web and native). The native toast can't be swiped away | Medium | E17 · E18 · E19 | `Dialog.tsx:62-80`; `toast.tsx:34-38`; `UndoToast.swift:53-64,171-193` | Enter and exit with `@starting-style` (values in the Emil report); pause the timer; drag to dismiss on native |
| U24 | **Native swipes don't follow the finger.** Paging in the stepper, sport history and meals day reacts only on release, with three different thresholds (60, 44, 80). The effort bar's swipe-up gives no feedback | Medium | E20 · E21 | `CookingStepperView.swift:292-299`, `HistoryView.swift:192-198`, `EffortBar.swift:51-54` | Track 1:1 and decide on distance **or** velocity, as `PhotoViewer.swift:72-92` already does |
| U25 | **Lists animate every background refresh and keyboard action** with `.animation(.default, value:)`. The Mac sidebar springs on every ⌘1/2/3 | Medium | E23 | `TasksRootView.swift:66`; `HandoffsListScreen.swift:86`; `RootSplitView.swift:206-210` | Animate only clears the user started (`rowClear`); change scope instantly from the keyboard |

### 4. Same app on three platforms

| # | Finding | Sev. | Seen by | Evidence | Fix |
|---|---|---|---|---|---|
| U26 | **Information architecture differs.** Web lists Portrait and Rêves as top-level places, while native puts them under Réglages. Native has its own assistant place (follow-ups, sentinel, approvals); the web folds it under "Discussion". The Mac Settings window holds those content screens too (U36) | Medium | X2 · A18 | `places.ts` ids; `Place.swift:157`; `DeepLink.swift:65-69`; `places.ts:76-77` | Decision D2, then one map for all three |
| U27 | **The README's iPhone images are out of date.** They show an "Autre" overflow tab and no assistant tab, which the code dropped in #125 | Low | A12 · X8 · I | `docs/images/iphone-0*.webp` | Re-render from the current build, light and dark |
| U28 | **Web Today has no detail pane, unlike the Mac**: opening a row leaves the inbox, so J/K triage breaks | Medium | I19 | Today on web vs `RootSplitView` | Use `ListDetail` for Today at desktop width |
| U29 | **Root titles change size from screen to screen** on the web (27 px on some roots, 18 px on others), and the toolbar repeats the h1 just under it | Medium | I9 | `SportScreen.tsx:178` and the Recipes, Reminders, Handoffs, Timers and Tasks roots use `t-title2`; `timers-empty-light-1280.png` | Large title on every single-pane root (§3.1); toolbar title only once the h1 has scrolled away |
| U30 | **Web shortcuts take over the browser's** (Ctrl/⌘R, Ctrl/⌘1–3), and tooltips say "Ctrl" on a Mac. Réglages is labelled with the device name ("PC") at the bottom of the sidebar | Medium | A21 · A22 | `useShortcuts.ts:50-68`; `Shell.tsx:138-141,178,187` | Alt+R and Alt+1–3 (or no modifier outside fields); ⌘ or Ctrl by platform; label "Réglages" with the device name as secondary text |
| U31 | **Tokens are copied by hand** from the asset catalog (50 colour sets) to `tokens.css`, plus feature tokens (`kb-*`) in feature CSS. U14 is the drift this causes | Medium | X5 | `Assets.xcassets/Colors`; `tokens.css`; `knowledge.css` | One source (JSON → xcassets + CSS), or at least a test that compares the two |
| U58 | **The web's settings icon is a sun, not a gear.** It reads as a light/dark switch; native uses `gearshape`. The web's 63 symbols are hand-drawn stand-ins for SF Symbols (`Icon.tsx`). Compared one by one with the native symbol they replace, the rest match, with three smaller gaps: **Sport** is a dumbbell where native shows a figure lifting (`figure.strengthtraining.traditional`), and the iPhone's Perso tab is now a house (`RootTabView.swift`) while DESIGN §3.1 still says `figure.run`; **Discussion** is one bubble where native has two; the "acknowledged" and "parked" states are outlined on the web and filled on native | Medium | found while reviewing the preview | `Icon.tsx:24-29`; `Feature.swift:42`; `ShellChrome.swift:335`; `Place.swift`; `StatusGlyph.swift:22-41` | A gear (done on the preview branch); figure glyphs for Sport and the Perso tab; filled status glyphs as native |
| U59 | **No compose "+" on the web.** On iPhone (Aujourd'hui and the hubs) and in the Mac toolbar, "+" opens a menu to create things in one tap: Rappel, Photo de repas, Repas en texte, Séance faite, Handoff, Minuteur, filtered by the space and by what the hub serves. The web has no such entry at any width: each form is reached only from its own screen, or the palette | Medium | A19 · verified | `ShellChrome.swift:23-105` (`ComposeMenu`); DESIGN §3.1, §3.3 | A "+" menu in the web toolbar with the same entries and filters, on phone and desktop |

### 5. macOS and iOS conventions

| # | Finding | Sev. | Seen by | Evidence | Fix |
|---|---|---|---|---|---|
| U32 | **The Aller menu changes with scope and features**, and misses Discussion, the assistant, Portrait, Rêves, Lieux, Mails and Recherche | Medium | A13 | `LineupCommands.swift:145`; `PaletteEngine.swift:443-466` | A fixed list in sidebar order; items disabled when the hub does not serve them |
| U33 | **No Show/Hide Sidebar command** (no `SidebarCommands()` / `ToolbarCommands()`) | Medium | A14 | `LineupApp.swift:55` | Add both to `.commands` |
| U34 | **Shortcuts take standard ones** (⌘T, ⌥⌘C). The ⌘C "Copier le lien" from §3.4 is missing. The Élément menu shows no key equivalents and contains a line of plain text | Low | A15 · A16 | `LineupCommands.swift:64,67,143,166-181` | Move "copier comme prompt" off ⌥⌘C; do ⌘C on a selected row or drop it from §3.4; ⌘ shortcuts for Fait and Acquitter |
| U35 | **"Open in a new window" is promised but missing.** §3.3 says the transcript and recipes can open in their own window; the app has one main window | Medium | A17 | `LineupApp.swift:49-63` | `WindowGroup(for: Route.self)` + context menu, or Decision D3 |
| U36 | **The Settings window is an 11-section sidebar holding content screens** (Portrait, Rêves, Sentinelle, Lieux…), while §3.3 says a tabbed Settings scene | Medium | A18 | `SettingsRootView.swift:6-40,227-260` | Real settings in 5–7 toolbar panes; content screens in the main window (D2) |
| U37 | **iPhone tabs come and go with the hub's features**, live (`onChange(of: hiddenSpaces)`). The HIG advises against hiding tabs | Medium | A11 | `RootTabView.swift:29-69` | Decide at pairing; afterwards keep the tab and show the existing "feature off" screen |
| U38 | **Runner labels shrink to 8–9 pt and ignore Dynamic Type** (`minimumScaleFactor` 0.6–0.7, no `@ScaledMetric`) | Medium | A23 · I25 | `RunnerParts.swift:107-156` | `@ScaledMetric` relative to `.footnote` / `.subheadline`, clamped at 11 pt |

### 6. Content and screens

| # | Finding | Sev. | Seen by | Evidence | Fix |
|---|---|---|---|---|---|
| U39 | **On a card warning that actions may come from an attacker, accepting is the easy path.** "Tout accepter" is the only solid, enabled button, and there is no "Tout refuser". A second confirmation softens it | Medium | I11 · verified | `ProposalCard.tsx:77-83,161-180`; `ProposalCard.swift:74,88,302`; `chat-light-420.png` | When the read is `hostile`, "Tout refuser" is the primary and "Tout accepter" a plain secondary, on all three apps |
| U40 | **Today goes beyond its own rule** ("one sentence and at most five rows"): up to 8 sections; the sentence says 13 while 5 rows show | Medium | I16 | DESIGN §1 vs §5; `today-light-1280.png` | À traiter first by default; En cours collapsed to one row past 2 items; hero below the inbox in Tout |
| U41 | **Internals in the copy**: "Ordinateur : windows", "Cet ordinateur est: mac", "(handoff.sh sign)", "Il faut TELEGRAM_BOT_TOKEN sur le serveur", "à Assistant", "Version web 0.1.0" (the release is 1.4.0) | Medium | I15 | `settings/copy.ts:9`; `handoffs/copy.ts:62,137`; `pairing-dark-1280.png` | Display names; capitalise sentence starts; commands and variables behind a "Comment faire ?" disclosure |
| U42 | **Web Settings mixes two group styles and puts "Déconnecter" mid-page** (score 25/40, the lowest) | Medium | I14 | `settings-*.png` | One inset-grouped style; destructive action last |
| U43 | **Images: a failed one looks like one still loading, forever; all load eagerly; the 16/10 placeholder jumps** to the real ratio | Medium | I13 · E25 | `HubImage.tsx:12-17`; `components.css:356-366` | Error state with retry; `loading="lazy"`; width and height or `aspect-ratio` from the hub's metadata |
| U44 | **Rows and banners shift when data arrives** (60 s refetch) | Medium | E24 | inferred from code; see the Emil report | Reserve the banner's space; keep row heights stable on refresh |
| U45 | **Long and non-Latin text breaks components**: a multi-line toast in a capsule, 26 px segmented items that wrap and clip, a menu that runs off-screen, zh headers letter-spaced | Medium | E26–E29 | `shell.css:284-300`; `components.css:209-219`; `dialog.css:164-188`; `base.css:127-133` | Radius that shrinks on wrap; `white-space: nowrap` + min sizes; `max-width` on menus; no tracking for `:lang(zh)` |
| U46 | **A coloured bar down one side of rounded cards** (handoff state, PR/run state, transcript and KB quotes), on the web and native; the card already has a glyph and a word | Low | I10 | `handoffs.css:105-111`; `dev.css:212-218`; `HandoffDetailScreen.swift:555-561` | A full 1 px tinted border or a tinted wash |
| U47 | **The Pro/Perso marker is a 6 px square or circle** with no key anywhere | Low | A26 · I17 | `components.css:31-43`; `SpaceMarker.swift` | 8 pt minimum, filled square vs ring, a one-time legend |
| U48 | **Smaller web items**: recipe overview with three equal actions and no primary (I21); nested cards on Meals (I22); kickers above every heading (I18); the knowledge map legend (I24); 11 px monospace refs and lone last words (I20); hold-to-talk with no `pointercancel` (E30); the effort drag leaks after release outside the track (E31) | Low | I · E | see the reports | One pass of `polish` |

### 7. Identity and writing (frontend-design)

The skill's verdict: the restraint is real, but on the web the identity the brief asks for
is partly missing or cancelled by accident, and the boldness is spent on chrome (labels,
outlines, capsules) instead of on the Today sentence, the one thing the app should be
remembered by.

| # | Finding | Sev. | Seen by | Evidence | Fix |
|---|---|---|---|---|---|
| U49 | **Bug: the base CSS loads after the feature CSS.** `main.tsx` imports `App` (and every feature's CSS) before `design/base.css`, so the base `.button` and `.field__input` win over about 30 feature rules of equal specificity. The cooking stepper's 60 px teal "Suivant" and the recipe overview's teal "Reprendre pas à pas" render as 32 px grey buttons. This is the root cause of I21 | High | F1 · verified | `main.tsx:3-6`; in the build, `.stepper__button{` at offset 94 444, base `.button{` at 152 146; `recipes-stepper-light-1280.png` | Import the design CSS before `App` (one line; done on the preview branch), or `@layer base, features` |
| U50 | **The Perso identity is missing on the web.** `--wash-perso` is defined and used nowhere (native draws it). `ui-rounded` exists only in WebKit, so Chrome, Edge, Firefox and Windows never see rounded Perso titles and numbers | High | F2 · verified | `tokens.css:48,143`; `HubScreen.swift:32`; `today-perso-dark-1280.png` | Draw the wash under Perso roots and the Perso Today sentence; a rounded fallback (e.g. Nunito, subset, `size-adjust`) only for `.t-rounded`, or decide the wash alone is the web's Perso warmth |
| U51 | **The Today sentence is set like every other title** (27 px), so the expressive budget is not spent. Cards are white on white with a hairline, where §12.3 separates them by background level | Medium | F3 · F4 | `today-light-1280.png`; `--bg` and `--bg-elevated` both `#fff` | A size of its own for the sentence (about 40 px on desktop); cards as Sheet on Paper with no border |
| U52 | **Label stacks and template marks.** 69 uppercase tracked section headers, including the Mac-style sidebar (earned on iOS, not on the web or Mac); three or four labels before the content on Portrait, Rêves and recipes; a wrapped context line that starts with an orphaned "·"; monospace beyond refs; capsules on every row | Medium | F5–F9 · F14 | `base.css:127-133`; `portrait-light-1280.png`; `ItemRow` context | Sentence case on desktop; at most one label per block; separators that never start a line; mono only for refs |
| U53 | **Attention red used for news** on the assistant card (all three apps), against §12.1 ("status colours mean nothing else") | Medium | F10 | assistant card | The tint or a neutral dot for news |
| U54 | **Prose runs 95–130 characters per line** on the handoff, PR and transcript panes; the stepper reads like a form on a wide screen | Medium | F12 · F13 | handoff/PR detail; `recipes-stepper-light-1280.png` | `max-width: 68ch`; a stepper laid out for reading at a distance |
| U55 | **One feature, up to four names.** Portrait is "Portrait", "Ce qu'il sait de toi", "Ce que l'assistant sait de toi" and "Ce qu'il apprend de vous"; Rêves and the standing approvals drift the same way | High | W1 | `shell/copy.ts:11`; `chat/copy.ts:37`; `hub_features.py:346,416`; `feature_groups.py:74` | One noun per thing in the nav, card, Fonctionnalités and toasts; the phrase as subtitle only |
| U56 | **_Vous_ and _tu_ on the same screen.** The server's feature catalogue speaks *vous* ("Vos espaces de stockage", "Ce qu'il apprend de vous") under the app's *tu*, with straight quotes, and calls the assistant "l'assistant" where the app says "Sam" | Medium | W2 · verified | `feature_groups.py:74,78,117,240,247,311`; `features-light-1280.png` | Rewrite the catalogue in *tu* with `’` and `assistant_name`; extend the copy test to the server fixtures |
| U57 | **Action and result use different verbs** ("Fait" → toast "Rappel terminé"); errors that report without directing; empty states that state instead of inviting; Journal alimentaire titled "Aujourd'hui" | Low | W3–W7 | `reminders/copy.ts:28,56-63,173` | One verb through the flow (§4.4 too); every error says what to do |

The skill also proposes a direction for the web inside the brief, mostly by subtraction:

- six colours: Ink, Paper, Sheet, Indigo, Ember for the Perso wash, Signal for "needs you";
- one new size: the Today sentence at 40 px;
- sentence case on desktop, no outlines, no decorative gradients.

It rejected a new display face, a coloured count and a big-number hero as the generic
moves.

## Where the skills agree, and where only one looked

Raised by all three skills or more: **phone touch targets (U2)**, **the drawer and phone
navigation (U4, U5)**, **the global reduced-motion rule (U17)**. Raised by two: light text
contrast (U12, U13, U14), the phone type scale (U1), input zoom (U3), the scope picker
(U6), safe areas (U8), theme-color (U9), runner labels (U38), the space marker (U47).

Each skill also found what only it looks for:

- **apple-design**: the Mac menu bar, Settings window, windows and shortcuts (U32–U36);
  the iPhone tabs that hide (U37); contrast computed for every token pair.
- **Emil**: motion bugs and gestures (U19–U25), press feedback (U7), layout shift (U43,
  U44), worst-case content (U45). Neither of the other two looks at motion at this depth.
- **impeccable**: the product questions. The hostile card (U39), Today's length (U40), the
  copy (U41), Settings (U42), the title hierarchy (U29), and the scored critique.
- **frontend-design**: identity and naming (U49–U57). It found the cause of I21 (no primary
  on the recipe overview): the cascade bug U49, not a design choice. It agrees with the
  kickers, the mono refs and the title sizes, and goes further on each. It keeps a left rule
  on quotations, where it is a typographic convention, and removes it from state cards
  (U46).

## Decisions taken with the owner

Recorded on 2026-12-10, after round 3.

- **Scope of this branch (`ui-audit-173`).** It fixes what the audit found without changing
  the design's direction and without new features:
  - the bugs (R1–R10, U19, U49);
  - accessibility and contrast;
  - the web on a phone brought to the iPhone's level;
  - the inconsistencies;
  - the hostile-proposal card.
- **The UI proposals come next, as draft pull requests built on this branch.** They may
  propose new interface, such as a new home, gestures or layouts, but no new features: no
  new data, no new server routes, no new behaviour.
- **Home.** One proposal should be a home that empties: a list of what waits, cleared item
  by item until « Rien ne t'attend. ».
- **Tout / Pro / Perso stays.** On a phone, the picker shows where it changes the content,
  as on the iPhone.
- **Creation stays as today.** "rappel demain 9h …" with its explicit verb, where it already
  exists.
- **Calendar.** Showing calendar events in the app is a feature, left for later.

These decisions settle D2 (the spaces) and the open questions at the end of round 3.

## Decisions to take

The code and DESIGN.md disagree here; one of them should move before the fixes start.

- **D1. Secondary text contrast.** Either DESIGN §14 says "4.5:1 for our own colours; the
  system's secondary text relies on Increase Contrast" (Apple's own position), or kicker and
  meta move to a custom colour on native as they must on the web (U12). The three apps
  should end up with the same answer.
- **D2. Where do Portrait, Rêves and the assistant's screens live?** Today: top-level
  places on the web, Réglages on the iPhone, the Settings window on the Mac. Proposal: in
  the main window under the assistant everywhere, and Settings holds settings only (U26,
  U36).
- **D3. Mac windows.** Build "open in a new window" for a transcript and a recipe, or drop
  it from §3.3 (U35). Likewise the sheet detents in §3.2: forms are full height in code,
  which the HIG allows; correct the spec.
- **D4. The phone web.** A bottom bar with the iPhone's five places (proposed) or a
  documented drawer. This shapes U1–U6.

## Proposed follow-up

One issue per batch, in this order. Each batch can ship alone.

1. **Contrast, tokens and the cascade** (U12–U16, U31, U49): small CSS and asset changes,
   one import moved, plus one test comparing the native and web tokens. Biggest gain for
   the least code.
2. **The web on a phone** (U1–U11, after D4): phone type column, touch sizing, input size,
   safe areas, theme-color, press states, bottom bar or a fixed drawer.
3. **Motion** (U17–U25): the reduced-motion rule, the wiggle bug, `HubMotion` on the web,
   native Reduce Motion, gestures that follow the finger.
4. **The Mac conventions** (U32–U36, after D2 and D3).
5. **Content** (U39–U48): the hostile card first, since it is about safety, then Today,
   the copy, Settings, images.
6. **Identity and naming** (U50–U57): one name per feature and *tu* everywhere first,
   since the copy is shared by the three apps; then the Perso wash and the Today sentence.
7. **Refresh the native evidence**: re-render the README iPhone images and run the snapshot
   tests on a Mac with Xcode, then check the native findings above against real renders.

## Round 2: workflows

Asked after round 1: where the buttons are, how many steps a task takes, and what to
change. Four agents walked 13 journeys (J1 triage Today … J13 the screens new on `main`):

- the web at phone width (390 × 844, touch);
- the web at desktop width (1280 × 800, mouse and keyboard);
- the native apps (iPhone, Mac, iPad, from code);
- the surfaces new on `main` since round 1.

On the web they clicked through for real on the mock hub, recording each tap's position.
Next to the round-1 skills they used two more:

- Vercel's [Web Interface Guidelines](https://github.com/vercel-labs/agent-skills/tree/main/skills/web-design-guidelines);
- [ui-ux-pro-max](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill), for its navigation, touch and
  forms rules.

Prefixes: `WP` web phone, `WD` web desktop, `VG` Vercel guidelines, `WN` native, `ND` new on `main`.

### The short version

The three apps share the same actions (done, acknowledge, snooze, park, rerun, new…). What
differs is **where** they sit, and the web lacks two whole layers the native apps have.

1. **Acting on an item without opening it.**
   - iPhone: swipe a row, long-press for a menu.
   - Mac: select it, press E / A / S / P, or right-click.
   - Web: a row only opens its item.
   - Clearing one item from Aujourd'hui:

     | Platform | Steps | You stay on Aujourd'hui |
     |---|---|---|
     | iPhone | 1 swipe | yes |
     | Mac | 1 key | yes |
     | Web desktop | 3 clicks | no |
     | Web phone | 5–6 taps | no |

   - The phone web ends on the PR list, not back on Aujourd'hui.
2. **Creating from anywhere.**
   - iPhone and Mac have:
     - a "+" menu;
     - ⌘N;
     - a palette that reads "rappel demain 9h appeler le garage" in one line;
     - widgets, Control Center buttons, Siri, quick actions, the Mac menu bar extra.
   - On the web:
     - "new" sits in six different places;
     - the palette cannot create anything (that sentence opened an unrelated session);
     - nothing works from outside the app.
3. **Primary actions out of reach.**
   - On the phone web, every main action of a detail screen is in the top third:
     Acquitter, Relancer, Approuver, Terminer, Reporter.
   - Forms put their save button under the keyboard.
   - The iPhone already does it right in one place: the PR's bottom action bar.
4. **Undo and confirmation follow no rule.**
   - Accepting a proposal confirms, but refusing never does and cannot be undone.
   - The new screens (Activité, Veilles, Dépôts) confirm deletes and offer no undo.
   - A confidential name is removed with one tap and nothing else.
   - "Reporter" exists in five versions with different presets.

### Bugs found on the way (small, ship first)

| # | Bug | Where |
|---|---|---|
| R1 | The transcript's new jump-to-bottom button is hidden under the "previous / next request" chevrons, so it can't be used (#234) | ND1; `TranscriptScreen` CSS, z-index 2 under 3 |
| R2 | A `.dialog` rule in `sessions.css` applies to every dialog in the app: tall forms outgrow the window and "Enregistrer" is off-screen (the sport log form is 820 px in an 800 px window) | WD7; `sessions.css:1019` |
| R3 | Dialog fields remove the focus ring with nothing in its place (about 50 inputs) | VG1; `dialog.css:103` |
| R4 | From Aujourd'hui, "Reporter" a PR opens the acknowledge form with the date off (4+ taps); the comment saying the snooze route doesn't exist is out of date, and `.snoozePullRequest` is already used by the PR list | WN1; `TodayActions.swift:111-113` |
| R5 | The web email card joins recipients with commas (DESIGN: one per line), greys out "Annuler l'envoi" and says "Afficher plus" for "Tout afficher" | ND2; `EmailProposal.tsx:243-245` |
| R6 | The reply quote shows raw Markdown (`**marché de Noël**`) on both platforms | ND4 |

Plus U49 (CSS order) and U19 (`timer-wiggle` twice) from round 1.

### Findings by theme

| Theme | Findings | Platforms |
|---|---|---|
| **Act from the row.** Web rows have no swipe, no "…", no hover action, no right-click menu, no keys on Aujourd'hui; Today has no detail pane. On iPhone, Today's primary action is a swipe only, while the same reminder has a checkbox in Rappels and on the widget | WP1, WD1, WN13, WN15, U28 | Web; iPhone |
| **One place to create.** No "+" on the web (U59); "new" in six places; a palette that only navigates; the one-line quick add exists on iPhone and Mac but nothing tells the user | WD3, WD4, WN6, U59 | Web; all |
| **The main verb in one slot.** Phone-web detail actions in the top third; native detail actions at the bottom for Dev and at the top elsewhere; Rappels' detail puts its actions in three body rows; the clearing verb styled three ways, inside "Plus" on Azure DevOps PRs; destructive next to normal (a Supprimer 4 px from a checkbox) | WP2, WN5, WD5, WD6, WP12, WD13, ND9 | All |
| **Forms that fit.** Save under the keyboard; "Noter sans photo" opens the photo form; Escape drops a filled form without asking; a 13-field watch form whatever the type; short choices in full-height sheets | WP5, WP7, WD10, VG2, ND10, WN11 | All |
| **One undo rule.** Proposals (accept confirms, refuse is final); deletes in Activité, Veilles, Dépôts; the mail "Toujours"; ⌘Z also fires "Réessayer"; undo shortcuts on some screens only | WN3, WN8, ND8, WP10, WP11, WD8, WN14 | All |
| **One "Reporter".** Five versions: Today's form, a full-height sheet for two presets, the menu bar at 09:00 whatever the hour, the notification's 1 h / Demain, the web's own dialog | WN2 | All |
| **"Needs you" everywhere.** Mail offers, watches and repos never show a count; "choses à connecter" lives inside Fonctionnalités only, and its rows lead nowhere on the web; the web can't disconnect another device | WN4, WN7, WP13 | All |
| **Way back and focus.** "Back" returns to the list, not where you came from; after opening a row, focus falls to the page and the detail's actions are 21 Tabs away; the chat card is 41 Tabs away | WP3, WD2, WD9 | Web |
| **Touch web.** No swipe between days or cooking steps; reply is a hidden 500 ms long press with no feedback; the palette's actions need Ctrl+Enter; the overflow menu is a desktop popover | WP8, ND3, WP9, WP4 | Web phone |
| **iPad.** The sidebar lists only the five tabs (no Pro/Perso sections, no counts), and an iPad with a keyboard gets none of the Mac's keys or menus | ND11, WN9 | iPad |
| **New screens repeat round 1.** 32–40 px targets, white on tint, smooth scroll ignoring reduced motion, the scope picker where it means nothing, titles shown twice, uppercase labels, `DEV_LOCAL_HOSTS` and "hub" in the copy, icons that drift | ND5, ND6, ND7, ND13–ND18 | Mostly web |

The native apps also have fast paths the web cannot match today: notification buttons
(Acquitter, Reporter à demain, Fusionner, Répondre), interactive widgets, Control Center
buttons, Live Activities, Siri, quick actions, the Now bar and the Mac menu bar extra. They
take J1, J3, J4, J5, J6, J8 and J9 down to one or two taps. On the web, the push
notifications (ntfy) could at least carry the same buttons.

### Design proposals

Ranked by steps saved for the effort.

**D1. One action table per kind of item, used everywhere** (WP1, WD1, WN1, WN13, WN15).
Each kind (PR, run, reminder, handoff…) gets one list of actions in code:

- a primary and secondary actions;
- a key for each;
- whether it is undone or confirmed.

Every surface draws from that list:

- iPhone: swipes and long-press;
- Mac: keys and right-click;
- web desktop: hover button, "…" menu, keys, right-click;
- web phone: swipe both ways, long-press, a visible "…";
- notifications and the menu bar extra.

Every reversible action runs at once behind the existing 5 s undo toast. Clearing an item
from Aujourd'hui becomes one gesture or one key on all three apps, and you stay on
Aujourd'hui. On the web, about 2–3 days. On native, the table mostly exists
(`TodayActions.swift`); what remains is WN1 and a visible checkbox.

```
Web desktop, Aujourd'hui                     Web phone, a row swiped left
┌──────────────────────┬───────────────┐     ┌────────────────────────────────┐
│ À traiter            │ PR #77        │     │ ! Paginate the order…  │Reporter│Plus│
│ ! Stabiliser… [Acq.]⋯│ CI à relancer │     │   shop-api · CI        │ (amber)│ ⋯  │
│ ! Fix the importer  ⋯│ [Relancer] ⋯  │     └────────────────────────────────┘
│ ! Paginate…         ⋯│               │     swipe right = Acquitter (full swipe fires it)
└──────────────────────┴───────────────┘     toast: « PR acquittée · Annuler »
 hover shows the main verb; A/S/P/E keys; right-click = the same menu
```

**D2. One way to create** (U59, WD3, WD4, WN6). There is a single "+" in the window toolbar
on every screen, with the iPhone's entries filtered by space and features:

- Rappel;
- Photo de repas;
- Repas en texte;
- Séance faite;
- Handoff;
- Minuteur.

In lists, N opens "new" for the list in view. The palette gets the Mac's create verbs and
its one-line reading. The Rappels quick field already reads "rappel demain 9h …", so that
code exists. The placeholder teaches it: « Cherche, ou écris "rappel demain 9h…" ». A
reminder from anywhere becomes Ctrl K, one line, Enter. About 1–1.5 days on the web.

**D3. A detail action bar in one place** (WP2, WN5, WD5, WD6, ND9). Every detail screen ends
with the same bar: the main verb, then "…", with destructive actions last and inside the
"…".

- On a phone: at the bottom, above the tab bar. It is the iPhone PR bar, which the code
  already has (`DevActions.swift:146-153`), made shared.
- On a desktop: in the detail header.

This moves Acquitter, Relancer, Approuver, Terminer and Reporter from the top third into
thumb reach, and puts Rappels, Veilles and Activité in line with the rest. About 2 days on
the web, 1 on iPhone.

```
Phone, any detail
┌──────────────────────────┐
│ ‹ Aujourd'hui      PR #77│  back returns where you came from (WP3)
│ …content…                │
│                          │
├──────────────────────────┤
│ [   Acquitter   ]  [ ⋯ ] │  main verb + overflow, 44 pt, above the tab bar
├──────────────────────────┤
│ Auj.  Disc.  Pro  Perso Rech│
└──────────────────────────┘
```

**D4. Forms as phone sheets** (WP5, WP7, WD10, VG2, ND10). On a phone, a form is a
full-height sheet with « Annuler · Titre · Ajouter » in its top bar, so the action is never
under the keyboard. On a desktop it stays a dialog sized to the window (and R2 is fixed).
Fields follow the path chosen:

- "Noter sans photo" opens straight on the text;
- a watch shows only the fields of its type.

Escape asks before dropping typed content. About 1.5 days, to be checked on a real iPhone.
The preview already makes phone dialogs full-height sheets with the actions in view; it
keeps them at the bottom for now.

**D5. One undo rule, written in DESIGN §1 and applied to every feature** (WN3, WN8, ND8,
WP10, WP11, WD8, WN14).

- **Reversible** (done, acknowledge, snooze, park, follow, a mail rule, a delete the hub
  can restore): instant, with the undo toast.
- **Leaves the app or cannot be undone** (merge, rerun, an email sent, accepting a
  proposal): confirmed.
- **Refusing a proposal**: gets the toast.

On the Mac, ⌘Z only undoes and Édition › Annuler shows what it will undo. Small per feature;
the toast already supports it.

**D6. One "Reporter" and "needs you" everywhere** (WN2, WN4, WN7).

- One snooze menu on all surfaces: Dans 1 h, Demain, Lundi prochain at the item's own hour,
  then "Choisir…" in a half-height sheet.
- Counts on the Mails, Veilles and Dépôts rows.
- Mail offers listed in "À traiter".
- A dot on the gear while something waits to be connected.

This needs a small hub API change for the counts.

**D7. iPad and the touch web catch up** (ND11, WN9, WP8, ND3).

- iPad sidebar sections with counts, and the Mac's commands and keys on iPad.
- Swipe between days and cooking steps on the touch web.
- Reply on touch web as a swipe that follows the finger, as on iPhone, instead of the
  hidden long press.

### Round 2 follow-up

Folded into the order above:

1. **First, the R bugs** together with U49 and U19: a handful of one-file fixes.
2. **The web on a phone** (batch 2) now includes D3 and D4.
3. **A new batch, "actions and creation"**, for D1, D2, D5 and D6 on all three apps: the
   biggest step saved per journey.
4. **iPad** (D7) joins the Mac conventions batch.

## Round 3: the native apps on screen, and three directions

### The native apps, run for real

Lineup-iOS ran on an iPhone 17 Pro simulator and Lineup-macOS on the Mac, both in demo mode.
This Mac cannot install Xcode 27.2, so the run used Xcode 26.3 and **iOS 26.3**, with the
deployment target lowered in a separate worktree. That took 16 small changes; the list and the
patch are kept with the run's notes. Navigation, screens and journeys are real. What iOS 27 adds
may look different: the floating tab bar, Liquid Glass, the iPhone Duo, side sheets.

**New bugs, seen on screen:**

| # | Bug | Where |
|---|---|---|
| R7 | Réglages › Espaces › Travail confidentiel shows raw keys ("settings.confidential.hosts", "….placeholder", "….help") on Mac and iPhone. The key is built by interpolation, so the existing translations in 4 languages are never found | `ConfidentialSettings.swift:34-36` |
| R8 | iPhone: the PR detail's bottom bar ("Fusionner", "…") is drawn behind the floating tab bar and cannot be used (may differ on iOS 27) | `DevActions.swift:146-153` |
| R9 | iPhone: the undo toast sits on the tab bar, so the first tap on a tab only dismisses it; in Recherche it hides the search field (may differ on iOS 27) | `UndoToast` placement |
| R10 | iPhone: pinned section headers on Aujourd'hui have no background, so their text prints over the rows | Today list |

**What the screen confirmed or corrected:**

- **Confirmed:** WN1 (R4), WN5 (worse: see R8), WN15, U32, U34, U35, U36, ND12.
- **Partly wrong:**
  - U33: "Toggle Sidebar ⌥⌘S" exists, but under Aide and in English.
  - U38: at the largest text size the runner's chips disappear rather than shrink.
- **Unclear from stills:** U16, U24, U25, U37.

**Other things seen on screen:**

- "Noter un repas" opens the photo-first form, with the text field last and unfocused.
- Duplicate actions:
  - "Fait" twice on a reminder;
  - "Commencer pas à pas" and ▶ on a recipe;
  - two "+" on the Mac in Handoffs.
- Detail titles change from screen to screen, and the meals day is titled "Aujourd'hui".
- The "Recherche" large title is nearly invisible.
- Mac menus:
  - Dictée appears twice and Emoji three times;
  - on AZERTY, ⌘1/2/3 show as ⌘& / ⌘É / ⌘".
- The first timer raises the system alarm permission in the middle of a search.

**Not tested:** iPad, notifications, widgets, Live Activities, quick actions, the menu bar
extra.

### Three directions that question DESIGN.md

Each direction was built as a clickable prototype on the demo data (`/lineup/proto`, branches
`proto/direction-a|b|c`). An adversarial critic then walked all three again on the same grid,
using scenarios its authors did not aim for:

- a 40-PR Monday;
- a Sunday without a calendar;
- keyboard only;
- the kitchen;
- the first day;
- dark mode.

| | A « L'assistant d'abord » | B « Une seule file » | C « Le fil du jour » |
|---|---|---|---|
| Idea | The home is the assistant: a short briefing, cards settled in place, one composer | Everything that waits is one queue sorted by urgency, cleared item by item; the rest in a Bibliothèque | The home is the day from now to tonight; Pro/Perso/Sam become colours; free time is where things go |
| Nielsen (/40, today 18) | 23 | **24** | 21 |
| Wins | Best glance: a 40-PR day stays at 5 cards | Best tool: 1 tap or E; one action rule with undo; unknown text falls back to search | Best idea: the "now" line, "Ensuite", visible free time; the only home with timers |
| Breaks | The composer guesses wrong ("poulet" goes to Sam as a message; "dîner chez Léa samedi" logs a meal now); on phone it covers the first card's button | A wall of red rows; Perso buried (vitamins row 16, five screens down on a heavy day); no way to hide Perso; merge in one tap | Its parser makes wrong reminders ("rappel demain 9h appeler le garage" → "Main appeler le garage" today 09:00); "Vu" writes nothing; needs a calendar API |
| Cost (critic) | 7–8 weeks, high risk | 6–7 weeks, medium risk | 2.5–3 months, high risk |

None of them ships as built. The critic proposes a hybrid, **« La file, avec ta journée »**,
for about 7–8 weeks across the three apps:

- **Home:** one sentence, which starts with the warning when something is hostile. Then B's
  queue: 5 + "N autres" on the phone, complete on desktop, with overdue Perso items guaranteed
  a place. Then a "Ta journée" band: Ensuite, what is running, the meals gauge, the workout. In
  the evening and at weekends the band moves above the queue.
- **Navigation:** Accueil · Bibliothèque · Recherche on iPhone; list and detail with ⌘K on Mac
  and desktop web.
- **Actions:** B's verb table with 5 s undo. Confirmation stays for merge, sending an email and
  accepting a proposal. There is one "Plus tard".
- **Creation:** one command line on every screen. It writes only on an explicit verb
  ("rappel", "repas", "codeur :") and shows a preview first. Anything else searches, with
  "Demander à Sam" last.
- **Spaces:** no Tout/Pro/Perso on every screen. Instead, one persistent "Masquer le perso"
  switch, for sharing a screen at work.

**Open questions for the owner:**

1. A queue to clear, or a page to glance at?
2. One "hide personal" switch, or none?
3. May a typed line create something without an explicit verb?
4. Is a calendar connection planned?

The critic also proposes a 15-minute test with the owner on the three prototypes to settle
them.

## What works

- **The point of view.** One indigo tint, the Today sentence, SF Rounded and a warm wash
  for Perso (on native; the web loses both, U50), an always-dark runner with one gradient
  ring. The restraint is real and rare.
- **One row grammar on all three apps** (`ItemRow`), the same sections, the same hero card:
  the apps already share content, so parity is mostly layout and sizing.
- **Native accessibility** (as listed in the summary), plus `onTint` and section headers
  already tuned for contrast.
- **Status is never colour alone** (except U15), and states follow DESIGN §10.
- **Keyboard paths**: command palette, J/K, Ctrl+Enter, shortcuts in tooltips, instant
  palette and menus. Web dialogs are modals done right (focus trap, restore, Escape).
- **The photo viewer's drag to dismiss** (`PhotoViewer.swift`) and the knowledge map's
  pointer handling are the gestures to copy elsewhere.
- **The app's own copy**: one tutoiement voice across four languages (the server's feature
  catalogue is the exception, U56).

## Appendix: the three reports

Each skill wrote its own report (every finding with its file and line, the rule it breaks
and a fix). They are not committed: this page carries their findings, and the ids below let
an issue quote the original. Mapping of their ids to this page:

U49–U57 come from frontend-design: U49 F1, U50 F2, U51 F3–F4, U52 F5–F9 and F14,
U53 F10, U54 F12–F13, U55 W1, U56 W2, U57 W3–W7. U58 was found while reviewing the
preview, by comparing every web symbol with the native one it stands for. U59 splits out
A19's compose menu.

| Here | apple-design | Emil | impeccable | cross-platform |
|---|---|---|---|---|
| U1 | A6 | | I8 | X3 |
| U2 | A4, A5 | E7 | I5 | X4 |
| U3 | | E3 | I6 | |
| U4 | A19 | | I7 | X1 |
| U5 | A7 | | I4 | |
| U6 | A20 | | I23 | |
| U7 | | E1, E2, E4 | | |
| U8 | A25 | E6 | | |
| U9 | A28 | E5 | | |
| U10 | | E33 | | |
| U11 | | E9, E10 | | |
| U12 | A1 | | I2 | |
| U13 | A2 | | I3 | |
| U14 | A3 | | I1 | |
| U15 | A9, A10 | | | |
| U16 | A8 | | | |
| U17 | A27 | E8, E32 | I12 | |
| U18 | | E22 | | |
| U19–U21 | | E11–E15 | | |
| U22 | | E16 | | X6 |
| U23 | | E17–E19 | | |
| U24 | | E20, E21 | | |
| U25 | | E23 | | |
| U26 | A18 | | | X2 |
| U27 | A12 | | (limits) | X8 |
| U28 | | | I19 | |
| U29 | | | I9 | |
| U30 | A21, A22 | | | |
| U31 | | | | X5 |
| U32–U36 | A13–A18 | | | |
| U37 | A11 | | | |
| U38 | A23 | | I25 | |
| U39–U42 | | | I11, I16, I15, I14 | |
| U43 | | E25 | I13 | |
| U44 | | E24 | | |
| U45 | | E26–E29 | | |
| U46, U47 | A26 | | I10, I17 | |
| U48 | | E30, E31 | I18, I20–I22, I24 | |
| D3 (detents) | A24 | | | |
