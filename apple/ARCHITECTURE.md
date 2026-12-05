# Lineup app architecture

How the native app, **Lineup** (iPhone, iPhone Duo and Mac), is built. The design is in
`apple/DESIGN.md`, the API in `docs/hub-api.md`. This file also holds the ordered build
items for the three tracks: the app, the intelligent-home-agent backend, and the session upload hook.

## 0. Names

| Thing | Value |
|---|---|
| Product and display name | **Lineup** |
| Xcode project | `Lineup` (`apple/Lineup.xcodeproj`, generated, never committed) |
| App targets and schemes | `Lineup-iOS`, `Lineup-macOS` (both build `Lineup.app`) |
| Bundle id | `org.example.lineup` (both platforms) |
| Extension bundle ids | `org.example.lineup.widgets`, `org.example.lineup.notifications` |
| App group | `group.org.example.lineup` |
| Keychain service and access group | `org.example.lineup` |
| Background task id | `org.example.lineup.refresh` |
| Deployment targets | iOS 27.0, macOS 27.0 |
| Toolchain | Xcode 27.2 at `/Applications/Xcode.app`, iOS 27.2 SDK |

"Hub" stays where it is a code name and not something a person reads: the package
`HubKit` and its targets (`HubCore`, `HubAPI`, `HubStore`, `HubDesign`, `HubIntents`),
type prefixes (`HubClient`, `HubImage`), the extension targets (`HubWidgets-iOS`,
`HubNotificationService`), the URL scheme `hub://`, the API path `/hub/v1`, and the
launch argument `-HubMock 1`. Older text that says "Hub" for the app means Lineup.

## 1. Choices

| Topic | Choice | Why |
|---|---|---|
| UI | SwiftUI, one codebase for iOS 27.0 and macOS 27.0, built with the iOS 27.2 SDK | One user, a Mac and an iPhone Duo; system components carry the design, and only an app built with the 27.1 SDK or later gets the Duo's system layout (DESIGN §19) |
| Language | Swift 6, strict concurrency | Actors for the network, the cache and the outbox |
| Project file | XcodeGen (`apple/project.yml`); the `.xcodeproj` is generated and not committed | Text diffs, no merge conflicts between agents |
| Shared code | A local Swift package, `HubKit`, with five library targets | `swift test` runs the logic on a Mac without a simulator; app and extensions share it |
| State | Observation (`@Observable`), one store per domain, injected with `@Environment` | No third-party architecture library |
| Offline cache | **A file cache of Codable snapshots**, not SwiftData | See §5 |
| Networking | `URLSession` with async/await, one `actor HubClient` | No dependency |
| Secrets | Keychain, shared access group | Token readable by the widget and notification extensions |
| Markdown | `swift-markdown` (Apple) parsed into native views | The only third-party package. No web view anywhere |
| Charts | Swift Charts | System |
| Tests | Swift Testing for `HubKit`; a small XCUITest smoke suite per platform | |

No web view, no JavaScript bridge: the timeline, effort and meal logic of the PWA's
`plan.js` is ported to Swift in `HubCore` with the same test cases.

## 2. Folder structure

```
apple/
  DESIGN.md
  ARCHITECTURE.md
  project.yml                      XcodeGen spec
  build/                           gitignored: DerivedData and screenshots (§9)
  Branding/                        the app icon sources (§3.1)
    Lineup.icon/                   Icon Composer document (icon.json, Assets/apex.svg, line.svg)
    lineup-ios-light-1024.png  lineup-ios-dark-1024.png  lineup-ios-tinted-1024.png
    lineup-macos-1024.png          flat 1024 px masters
    lineup_icon.swift              the script that drew all of the above
  Config/
    Base.xcconfig                  bundle ids, team, versions
    Debug.xcconfig  Release.xcconfig
    Lineup.entitlements  LineupMac.entitlements  Extensions.entitlements
  Packages/HubKit/
    Package.swift
    Sources/
      HubCore/                     no UI, no network
        Models/                    Codable types of docs/hub-api.md, one file per resource
        Workout/                   Timeline, Estimate, LogDraft, Effort, RunState
        Meals/                     Moment, Gauge
        Time/                      WeekStart, Formatters (duration, clock, French dates)
        Timers/                    KitchenTimer model and rules
        Space.swift  Attention.swift  WaitingCode.swift
      HubAPI/                      HubClient, Endpoint, APIError, per-resource requests, MockHubClient
      HubStore/                    CacheStore, Outbox, KeychainStore, Preferences, LocalState, ImageStore
      HubDesign/                   Tokens, Assets.xcassets, components of DESIGN.md §12.4, AdaptivePanes,
                                   Common.xcstrings (shared words and ErrorCopy only, §10)
      HubIntents/                  App Intents and entities shared by the app, widgets and controls
    Tests/
      HubCoreTests/  HubAPITests/  HubStoreTests/  HubDesignTests/
      Fixtures/                    JSON samples of every API response
  App/
    Shared/                        compiled into both app targets
      LineupApp.swift              @main, scenes
      AppModel.swift               scope, router, pairing state, stores
      Navigation/                  Router, DeepLink, Route, FeatureRegistry (§4.1)
      Stores/                      one @Observable store per domain
      Features/                    one folder per feature; each owns <Feature>.xcstrings (§10)
        Today/  Dev/  Reminders/  Handoffs/  Tasks/  Sessions/
        Sport/  Runner/  Recipes/  Timers/  Meals/  Knowledge/
        Search/  Onboarding/  Settings/
      Services/                    AudioCues, Speech, Haptics, WorkoutEngine, TimerEngine,
                                   Notifications, BackgroundRefresh, Spotlight, AppLock
    iOS/                           RootTabView, NowBar, Info.plist, launch screen
    macOS/                         RootSplitView, Commands, CommandPalettePanel, MenuBarExtra, Info.plist
  Extensions/
    Widgets/                       widgets, controls, WorkoutActivity, TimersActivity (ActivityKit, iOS)
    NotificationService/           fetches the text of an Azure DevOps notification
  UITests/
    HubUITests/                    smoke flows against MockHubClient
  SnapshotTests/
    MacSnapshots/                  renders every screen of the Mac app to PNG files (§9.4)
```

A feature folder holds its views and view-specific helpers only. Anything two features
need goes down into `HubKit`. This keeps each build item in its own folder.

## 3. XcodeGen layout (`apple/project.yml`)

```yaml
name: Lineup
options:
  bundleIdPrefix: org.example
  deploymentTarget: { iOS: "27.0", macOS: "27.0" }
  createIntermediateGroups: true
settings:
  base:
    SWIFT_VERSION: "6.0"
    SWIFT_STRICT_CONCURRENCY: complete
configFiles: { Debug: Config/Debug.xcconfig, Release: Config/Release.xcconfig }
packages:
  HubKit: { path: Packages/HubKit }
targets:
  Lineup-iOS:
    type: application
    platform: iOS
    sources: [App/Shared, App/iOS, Branding/Lineup.icon]
    dependencies:
      - { package: HubKit, product: HubCore }
      - { package: HubKit, product: HubAPI }
      - { package: HubKit, product: HubStore }
      - { package: HubKit, product: HubDesign }
      - { package: HubKit, product: HubIntents }
      - { target: HubWidgets-iOS }
      - { target: HubNotificationService }
    settings:
      base:
        PRODUCT_NAME: Lineup
        PRODUCT_BUNDLE_IDENTIFIER: org.example.lineup
        INFOPLIST_KEY_CFBundleDisplayName: Lineup
        ASSETCATALOG_COMPILER_APPICON_NAME: Lineup
  Lineup-macOS:
    type: application
    platform: macOS
    sources: [App/Shared, App/macOS, Branding/Lineup.icon]
    dependencies: [same five products, { target: HubWidgets-macOS }]
    settings: { base: { same four settings } }
  HubWidgets-iOS:
    type: app-extension
    platform: iOS
    sources: [Extensions/Widgets]
    settings: { base: { PRODUCT_BUNDLE_IDENTIFIER: org.example.lineup.widgets } }
  HubWidgets-macOS:
    type: app-extension
    platform: macOS
    sources:
      - path: Extensions/Widgets
        excludes: ["LiveActivities/**"]
    settings: { base: { PRODUCT_BUNDLE_IDENTIFIER: org.example.lineup.widgets } }
  HubNotificationService:
    type: app-extension
    platform: iOS
    sources: [Extensions/NotificationService]
    settings: { base: { PRODUCT_BUNDLE_IDENTIFIER: org.example.lineup.notifications } }
  HubUITests-iOS: { type: bundle.ui-testing, platform: iOS, sources: [UITests/HubUITests] }
  HubUITests-macOS: { type: bundle.ui-testing, platform: macOS, sources: [UITests/HubUITests] }
  MacSnapshots: { type: bundle.unit-test, platform: macOS, sources: [SnapshotTests/MacSnapshots], dependencies: [{ target: Lineup-macOS }] }
schemes:
  Lineup-iOS: { build: { targets: { Lineup-iOS: all } }, test: { targets: [HubUITests-iOS] } }
  Lineup-macOS: { build: { targets: { Lineup-macOS: all } }, test: { targets: [HubUITests-macOS] } }
  Lineup-macOS-Snapshots: { build: { targets: { Lineup-macOS: all } }, test: { targets: [MacSnapshots] } }
```

The file in the repository follows this layout as the targets arrive: A1 wrote the two app
targets, `MacSnapshots` and their schemes; the widget, notification and UI test targets are
added by the items that bring their code (A18, A19, A23), since an extension target cannot
build empty. Builds are unsigned by default (`CODE_SIGN_IDENTITY = -`, no team), which is
what simulators, CI and the snapshot tests need. A computer that signs adds a gitignored
`Config/Signing.xcconfig` with `DEVELOPMENT_TEAM`, `CODE_SIGN_STYLE = Automatic` and
`LINEUP_SIGNED = YES`. An unsigned Mac build takes `LineupMacLocal.entitlements` (sandbox,
network, camera, photos), because an App Group or a Keychain group needs a provisioning
profile on macOS; a signed one takes `LineupMac.entitlements` with every capability.

### 3.1 App icon

The sources are in `apple/Branding/`, copied from the icon work of 2026-11-26:
`Lineup.icon` (the layered Icon Composer document: an orange apex and a white line on
an indigo gradient, with dark and tinted variants), four flat 1024 px masters, and
`lineup_icon.swift`, which regenerates all of them
(`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift apple/Branding/lineup_icon.swift`).

Item A1 wires the icon this way:

1. **`Lineup.icon` is a source of both app targets** (`Branding/Lineup.icon` in
   `sources`, as above) and `ASSETCATALOG_COMPILER_APPICON_NAME` is `Lineup`, the
   document's name without its extension. Xcode compiles it into every size and
   appearance (light, dark, tinted, clear) for iOS and macOS. This is the preferred
   route: one document, the system's own glass and tints.
2. **If XcodeGen does not add the `.icon` folder as one file** (it must appear in the
   project as a single resource, not as a group holding `icon.json` and two SVGs), add
   it explicitly with `- path: Branding/Lineup.icon` and `type: file`, `buildPhase:
   resources`.
3. **Fallback, only if the document does not compile**: an `AppIcon.appiconset` in
   `App/Shared/Assets.xcassets` built from the masters (`lineup-ios-light-1024.png` as
   the default, `-dark-` and `-tinted-` as the iOS appearance variants,
   `lineup-macos-1024.png` scaled to the macOS sizes with `sips`), and
   `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`. A1 says in its report which route it
   took.

A1 checks the result on the simulator's Home Screen (light and dark) and in the built
Mac app's `Contents/Resources`. The widget extensions need no icon of their own.

Capabilities (in the entitlements files): App Group `group.org.example.lineup`,
Keychain access group, Push Notifications, Time Sensitive Notifications, Live Activities
(`NSSupportsLiveActivities`), AlarmKit usage, background modes `remote-notification`,
`audio` and `fetch`, camera and photo usage strings, Face ID usage string, Focus filter.
The Mac app is sandboxed with outgoing network access.

Live Activities are part of the iOS widget extension (`Extensions/Widgets/LiveActivities`),
as ActivityKit requires.

## 4. State and data flow

```
SwiftUI views ── read ──▶ @Observable stores ── load / mutate ──▶ Repository functions
                                                      │
                          ┌───────────────────────────┼─────────────────────────┐
                          ▼                           ▼                         ▼
                    CacheStore (actor)          HubClient (actor)          Outbox (actor)
                    App Group files             URLSession                 App Group file
```

- **`AppModel`** (`@Observable`, `@MainActor`): `scope`, `Router` (one ordered path per
  tab on iPhone; on Mac the sidebar item, the list column, the detail item and what is
  pushed beyond it), `pairing` state, and the stores. It is created
  once in `LineupApp` and injected with `.environment`.
- **Stores** (`@Observable`, `@MainActor`), one per domain: `OverviewStore`, `DevStore`,
  `RemindersStore`, `HandoffsStore`, `TasksStore`, `SessionsStore`, `GuidesStore`,
  `LogsStore`, `MealsStore`, `DevicesStore`. Each exposes
  `state: Loadable<Value>` (`.empty`, `.cached(value, at)`, `.fresh(value, at)`,
  `.failed(error, lastValue)`), `refresh()` and its mutations.
- **Read path**: a store first publishes the cached snapshot, then calls the API with
  the snapshot's ETag. `304` only updates the "checked at" time. Views never wait for
  the network to show content.
- **Write path**: optimistic. The store applies the change to its value, then sends it.
  Reversible writes go through `ToastCenter` (`HubDesign`), which holds them for 5 seconds
  (the undo toast) and sends them when the toast expires, is replaced or leaves. Every
  write then goes through `Repository.send`. Order holds per item (§5, "Who flushes, and
  in which order"): a write on an item that has a queued write flushes the queue first and
  is queued behind it while any remain, so two changes to one item keep their order after
  an offline spell; a write on another item goes out at once. A failure reverts the value and surfaces an `APIError`; a
  network failure moves the request to the outbox instead. Stores decide with
  `APIError.queuesWrite` (offline, timed out, transport, or a bare proxy answer such as
  `502` or `503` while the agent restarts); `isConnectivity` only drives the offline
  banner.
- **Local-only engines** (`App/Shared/Services`): `WorkoutEngine` (the runner's state
  machine over `HubCore.Timeline`, driven by a monotonic clock) and `TimerEngine`
  (kitchen timers by end instant). Both persist through `LocalState` and drive the Live
  Activities, the Now bar and the local notifications.
- Views contain no networking and no persistence code. A view model is added only where
  a screen has real local logic (runner, log form, reminder form, palette).

### 4.1 The shell predefines every entry

The feature items run in parallel after A7, one agent per feature, and two agents must
never edit the same file. So A7 writes, once, everything that names a feature from the
outside, and each feature item only fills its own folder.

- **`Route`** (`Navigation/Route.swift`) already holds every case of the app: every
  list, detail, sheet and cover of DESIGN §3.1, §6, §7 (Savoir and its fiche included),
  §8 and §9. **`DeepLink`** already parses every link of DESIGN §3.6, `hub://note/<id>`
  included. The iPhone tabs, the rows of the two hubs, and every Mac sidebar item are
  already in `RootTabView`, the hub screens and `RootSplitView`.
- **`RouteView`** (`Navigation/RouteView.swift`, the feature registry) maps each route to
  the root view of the feature that owns it, one view per feature folder, created before
  the wave and filled by the feature's item:

  ```swift
  // App/Shared/Features/Reminders/RemindersRootView.swift, filled by A10
  struct RemindersRootView: View {
      let route: RemindersRoute
      var body: some View { FeaturePlaceholder(.reminders, route: .reminders(route)) }
  }
  ```

  There is one per feature folder (`TodayRootView`, `DevRootView`, `RemindersRootView`,
  `HandoffsRootView`, `TasksRootView`, `SessionsRootView`, `SportRootView`,
  `RunnerRootView`, `RecipesRootView`, `TimersRootView`, `MealsRootView`,
  `KnowledgeRootView`, `SearchRootView`, `OnboardingRootView`, `SettingsRootView`), each
  showing `FeaturePlaceholder`: the screen's title, its SF Symbol, "Bientôt." and the
  route, so the whole app can be walked, and captured on every device, before any feature
  exists. Until A7's tab and split views land, `PlaceholderShell` lists them all and
  `-HubFeature <name>` (`today`, `dev`, `reminders`… as in `Feature`) opens one directly.
- A feature reads its store and the engines with `@Environment(RemindersStore.self)` and
  the like (`lineupEnvironment(_:)` in `AppModel.swift` puts them all there), navigates
  with `NavigationLink(value: Route…)` or `Router.open(_:)` (the route's `presentation`
  says push, sheet or cover), shows toasts through `ToastCenter`, and publishes what the
  focused row can do with `.focusedSceneValue(\.itemActions, …)` for A17's menus.
  Previews use `.previewEnvironment()` (the fixtures on the fixed clock); Mac snapshots
  add `SnapshotTests/MacSnapshots/<Feature>Snapshots.swift` calling
  `snapshotScreen(_:named:)`.
- A feature item replaces the body of its own `<Name>RootView` (keeping `init(route:)`)
  and adds files to its folder. It does not touch `Route`, `DeepLink`, `Router`, the tab view, the split
  view, the hubs, another feature's folder or `HubDesign/Common.xcstrings`. If it needs
  a route that A7 forgot, it says so in its report instead of adding it, and the
  merge adds it once.
- The same holds for the stores: every store of the list above, plus `SettingsStore`
  (`GET`/`PUT /settings`) and `KnowledgeStore`, exists with its `Loadable` state and
  `refresh()` on `HubStore.Repository`; a feature item adds mutations to the store it
  owns (§4.2) only. An item that needs more from a store it does not own adds an
  `extension` in its own folder (computed values and methods, no stored property).
- **Panes (the rule every list follows).** The shell owns the panes; a feature never
  nests its own `AdaptivePanes`. On iPhone each tab is one `AdaptivePanes` over one
  ordered path held by the router (`Router.stacks[tab]`: everything the tab's root
  opened, in order). Its leading lists sit in the list pane, which therefore always
  shows the deepest list (the hub, then the section's list with Back to the hub); the
  first item after them is the detail pane; the rest is pushed on the detail pane's
  stack. With one pane, the whole path is one stack, so folding only regroups the same
  path (DESIGN §19.5). `Route.isList` says which routes are lists. On the Mac the list
  column is the list and the detail column the item. So, in a feature:
  - a list screen draws its rows in a **`PaneList`** (in place of `List`, styled the
    same way): a plain `List` on iPhone, and on the Mac list column
    `List(selection:)` over the column's selection, so the rows get the native
    highlight, focus, ↑ ↓ and Return (DESIGN §3.4), and A17's J / K drive the same
    selection;
  - a row of a **list** that opens something is a `PaneLink(value: Route…)`: it opens
    the value one level below that list (in the detail pane beside it when that list is
    the list pane, pushed otherwise, in the Mac's detail column). It highlights and
    drops its chevron only when its value lands in the detail beside the list; a value
    that is itself a list (a hub row, "Tout voir") slides into the same pane and keeps
    its chevron. On the Mac, inside a `PaneList`, a row whose value opens in the detail
    is a tagged row of the list's selection, and a row that opens a list stays a button
    (arrow keys never push a list). `PaneLink` works in every list the shell draws, the
    hub and a section's list alike;
  - on the Mac a list opened from the list column (Historique from Sport, the reminders
    of both spaces) is pushed on the column's stack (`Router.contentPath`), Back leading
    to the sidebar item's list; Recherche keeps one identity whatever the query and gets
    the query as a new `SearchRoute` value, so it never rebuilds while typing;
  - a **detail** goes deeper with `NavigationLink(value: Route…)` or
    `Router.push(_:)`; a sheet or a cover with `Router.open(_:)`;
  - nothing reads the device, the screen size or the pose. `\.paneContext.isDetailPane`
    and `\.shellColumn` say where a view is drawn when a layout must differ.
- **Sheets and covers (the rule every presentation follows).** One view presents one
  sheet, so the router holds three: `sheet` over the main window, `cover` (the runner,
  the cooking stepper, the photo viewer, onboarding) and `coverSheet`, a sheet opened
  while a cover is up, which the cover presents itself. A feature only calls
  `Router.open(_:)` and `dismiss()`; the router picks the slot:
  - a **sheet** opened while a cover is up is the cover's (Ingrédients from the stepper,
    Minuteurs or the outline from the runner, edit from the photo viewer), on iPhone
    always, on the Mac when the cover's window is the key window (else the main
    window's), and over onboarding's sheet. A cover closing takes its sheet with it;
    `dismiss()` closes the cover's sheet, then the cover, then the main sheet;
  - a **cover** opened over a sheet sits above it; the sheet is there when it closes;
  - a **push** never ends a workout or a recipe in progress. From inside the runner or
    the stepper (a link in a step, the Bilan) it goes on the cover's own stack
    (`Router.coverPath`), Back leading to the step; from outside (a notification, a
    widget, a link) it lands in its place under the cover, where it is when the cover
    closes. The **photo viewer** is the only cover a push closes. On the Mac a cover is
    its own window and a push always goes to the main window;
  - a **link followed inside the app** (`InAppLinks`, `Router.follow(_:from:)`): from a
    sheet the sheet closes first, from a detail it goes one step deeper with Back to that
    detail, elsewhere as `open(_:)` says. `hub://guide/<id>` opens the programme, guide
    or recipe its kind says, as from outside;
  - during **onboarding** nothing from outside opens: links and quick actions wait until
    it closes (`AppModel.heldRoute`), so no route escapes a flow that cannot be closed.
    A pairing link still reaches its confirmation.

### 4.2 Ownership

The items below are built at the same time, each in its own worktree. Paths are under
`apple/`; `App/Shared/` is shortened to `Shared/` and `Packages/HubKit/Sources/` to `Kit/`.
An item writes only the paths of its row. Anything else it needs goes in its report.

| Item | Owns |
|---|---|
| **A5** Store layer | `Kit/HubStore/**` (`CacheStore`, `Outbox`, `KeychainStore`, `Preferences`, `LocalState`, `ImageStore`, `Loadable`, `Repository`), `Packages/HubKit/Tests/HubStoreTests/**`. Public signatures stay; bodies may change |
| **A7** App shell and pairing | The write path's triggers (§5): `Outbox.flush` at launch, when `NWPathMonitor` reports a path and after any successful request, and `CacheStore.applyRetention` at launch, all from `AppModel`. The pairing screen shows a Keychain failure (§7) instead of failing silently. `Shared/LineupApp.swift`, `Shared/AppModel.swift`, `Shared/Navigation/**` (`Route`, `Router`, `RouteView`, `Feature`, `FeaturePlaceholder`, `ItemActions`, `ShellCopy`, `Shell.xcstrings`, `DeepLink`; deletes `PlaceholderShell`), `Shared/Features/Onboarding/**`, `App/iOS/` except `NowBar/` (`RootTabView`, the two hubs, the unpaired banner), `App/macOS/` except `MenuBarExtra/` and `Commands/` (`RootSplitView`), `SnapshotTests/MacSnapshots/ScreenSnapshot.swift` and `GallerySnapshots.swift`. The wiring of every `<Name>RootView`, `NowBar`, `PersoHero`, `CommandPalettePanel`, `LineupCommands` and `LineupMenuBarExtra` into the tabs, sidebar and scenes. `Info.plist` files of the app |
| **A8** Aujourd'hui | `Shared/Features/Today/**` (with `PersoHero`), `Shared/Stores/OverviewStore.swift`, `Kit/HubCore/Today/**` (the sentence, shared with widgets and the menu bar) |
| **A9** Dev activity | `Shared/Features/Dev/**` (with the "Confier à Claude" sheet for every `HandoffDraftRequest.AboutKind`), `Shared/Stores/DevStore.swift` |
| **A10** Rappels | `Shared/Features/Reminders/**`, `Shared/Stores/RemindersStore.swift` |
| **A11** Handoffs, tâches | `Shared/Features/Handoffs/**`, `Shared/Features/Tasks/**`, `Shared/Stores/HandoffsStore.swift`, `Shared/Stores/TasksStore.swift` |
| **A12** Sessions | `Shared/Features/Sessions/**`, `Shared/Stores/SessionsStore.swift` |
| **A13** Sport | `Shared/Features/Sport/**`, `Shared/Stores/GuidesStore.swift`, `Shared/Stores/LogsStore.swift` |
| **A14** Runner, Bilan | `Shared/Features/Runner/**`, `Shared/Services/WorkoutEngine/**`, `AudioCues/**`, `Speech/**`, `Haptics/**`, `Kit/HubDesign/Components/Workout/**` (`EffortPill`, `EffortTrack`, `FeelingPicker`, `PhaseRing`, the effort sheet), a `Workout.xcstrings` table in `Kit/HubDesign/Resources/` if those need words |
| **A15** Recettes, minuteurs, Now bar | `Shared/Features/Recipes/**`, `Shared/Features/Timers/**`, `Shared/Services/TimerEngine/**`, `App/iOS/NowBar/**`, `Kit/HubDesign/Components/Timers/**` (`TimerRing`) |
| **A16** Journal alimentaire | `Shared/Features/Meals/**`, `Shared/Stores/MealsStore.swift`, `Kit/HubDesign/Components/Meals/**` (`BandGauge`) |
| **A24** Savoir | `Shared/Features/Knowledge/**`, `Shared/Stores/KnowledgeStore.swift`, `Kit/HubCore/Knowledge/**`, `Kit/HubDesign/Components/Knowledge/**`, the `map.*` / `kb.*` colours in a `Knowledge/` folder of `Kit/HubDesign/Resources/Assets.xcassets/`, its fixtures (`kb-*.json`) and tests. The model and the three endpoints already exist |
| **A17** Recherche, palette, clavier | `Shared/Features/Search/**`, `App/macOS/Commands/**` (`LineupCommands`, `CommandPalettePanel`, the palette engine if it stays app-side) |
| **A18** Notifications | `Shared/Services/Notifications/**`, `Extensions/NotificationService/**`, `Kit/HubIntents/Notifications/**` (the action intents), its own `HubNotificationService` target block in `project.yml` |
| **A19** Intents, widgets, contrôles | `Kit/HubIntents/**` except `LiveActivities/` and `Notifications/`, `Extensions/Widgets/**` except `LiveActivities/` (with the `@main` bundle, which lists `WorkoutActivity()` and `TimersActivity()` under `#if os(iOS)`), `Shared/Services/Spotlight/**`, its own `HubWidgets-iOS` / `HubWidgets-macOS` target blocks in `project.yml` |
| **A20** Live Activities | `Extensions/Widgets/LiveActivities/**` (`WorkoutActivity`, `TimersActivity`), `Kit/HubIntents/LiveActivities/**` (the attributes and `LiveActivityIntent`s), `Shared/Services/LiveActivities/**` (drives the activities from the two engines' state). Its `project.yml` lines (`NSSupportsLiveActivities`) in a separate block |
| **A21** Menu bar extra | `App/macOS/MenuBarExtra/**`. A `project.yml` block only if the hotkey needs one |
| **A22** Réglages | `Shared/Features/Settings/**`, `Shared/Stores/DevicesStore.swift`, `Shared/Stores/SettingsStore.swift`, `Shared/Services/AppLock/**`, `Shared/Services/BackgroundRefresh/**` (which also flushes the outbox and applies the cache retention on each background run). The outbox screen of Réglages › Données ("Réessayer", "Abandonner") |

Shared files:

- **Strings**: each item writes only its own table (`Features/<X>/<X>.xcstrings`, all created
  empty; `Shell.xcstrings` is A7's). `HubDesign/Common.xcstrings` and `HubCore/Core.xcstrings`
  are closed; a missing shared word stays in the item's own table and is named in its report.
- **`project.yml`**: edited only by A18, A19, A20 and A21, each for its own target or keys,
  in a separate block, never by moving another block. Source folders are picked up as they
  are, so adding files never needs an edit.
- **`Package.swift`**: closed. `HubIntents` already exists and is linked into both apps.
- **Stores and engines**: one owner each (table above). Another item reads them from the
  environment and adds an `extension` in its own folder; the public API of the placeholder
  services and components (`WorkoutEngine`, `TimerEngine`, `Notifications`, `AppLock`,
  `LiveActivities`, `PhaseRing`, `TimerRing`, `BandGauge`, …) keeps its signatures, and a
  change is named in the owner's report.
- **`Route`**: A7's. A route an item misses goes in its report.

## 5. Offline cache: files, not SwiftData

The app caches **server-owned snapshots** that are replaced whole (a list of PRs, a day
of meals, a guide) and reads them back by key. It never queries across them: the only
real query, full-text search over sessions, runs on the server.

A file cache fits this better than SwiftData:

- No schema or migrations to maintain while the API is still moving: a snapshot that no
  longer decodes is dropped and fetched again.
- It is shared with the widget and notification extensions through the App Group with
  plain atomic file writes; SwiftData across processes means a shared SQLite store and
  its contention.
- It is trivially testable in `swift test` and easy to wipe ("Vider le cache", unpair).
- Volumes are small: a few megabytes of JSON, plus images.

Layout, under the App Group container:

```
Cache/
  snapshots/<key>.json          {"etag", "fetched_at", "body"}; keys: overview-all, dev, reminders,
                                handoffs, tasks, guides, guide-<id>, logs-<week start>, meals-<date>,
                                sessions-list, session-<id>, session-<id>-messages-<page>,
                                kb-graph, kb-note-<id>
  images/<sha256>.<ext>         guide images and meal photos (immutable, named by hash)
State/
  outbox.json                   pending writes
  outbox/<id>.body              a pending write's body over 64 KB (a meal photo)
  outbox.corrupt.json           an outbox.json that no longer parsed, moved aside
  local.json                    run:<guideId>, check:<guideId>, cook:<guideId>, timers, pending effort queue
  preferences.json              scope, launch_scope, sound, voice, voice_identifier, voice_rate,
                                haptics, sounds_when_silenced, keep_screen_on, live_activities,
                                notification_categories, hide_work_titles, badge, lock_pro,
                                show_automations, appearance, list_density
```

- Files are written atomically with file protection "complete until first user
  authentication". `CacheStore` is an actor and the only writer.
- A snapshot's `body` is the answer as the server sent it (`Fetched.modified`'s `body`),
  never the decoded model encoded again: re-encoding would drop the fields and enum values
  an older build does not know, and the `304`s that follow would keep them dropped after
  the app is updated.
- Retention: logs 8 weeks, meals 30 days, transcripts and fiches opened in the last 30
  days (LRU, 200 MB cap for images, transcripts and fiches together).
- **Outbox**: an ordered list of `{id, idempotency_key, method, path, body, created_at,
  attempts, label}`. It is flushed at launch, when `NWPathMonitor` reports a path, and
  after any successful request. `4xx` answers other than `408` and `429` stop retrying
  and mark the entry failed, with "Réessayer" and "Abandonner" in Réglages › Données.
  Only an answer carrying the hub's error envelope `code` counts as the hub's: a bare
  `404`, `502` or `503` is the reverse proxy while the agent is down or restarting, so
  the entry stays queued, and a bare `401` does not revoke the pairing.
  Entries carry a French `label` ("Séance du 24 nov.", "Repas de 12:40") for that
  screen. A body over 64 KB (a meal photo) is kept in `State/outbox/<id>.body`, named by
  the entry's `body_file`, and deleted when the entry is sent or abandoned; a body file no
  entry names (a process killed between the two writes) is swept by
  `HubStores.maintain` once it is an hour old. A body file that is gone fails its entry
  (`invalid`); one that cannot be read now stops the flush. An entry this build cannot
  decode stays in the file untouched, at its place in the queue; a file that does not
  parse is moved to `State/outbox.corrupt.json` before the next write
  (`Outbox.hasCorruptCopy`, for Réglages › Données), and one that exists but cannot be
  read makes the write throw instead of replacing it.
- A refused entry does not hold back the later writes on its item: they are sent.
  "Réessayer" puts the entry at the end of the queue, so it is sent after them, as the
  outbox screen shows (a refused "done" retried after a "restore" ends as done).
- **`local.json` and `preferences.json`** that exist but cannot be read now (before the
  first unlock) are never taken for empty ones: the stores keep the value read last, and
  a change throws `SharedStateError.unreadable` instead of writing over the file. Every
  change is a read-modify-write of the file: a caller changes one timer or one run with
  `LocalState.updateTimers` and `updateRun(for:)`, never by saving the board or run it
  held, which would undo another process's write (a timer cancelled from a widget).
- **Seeing another process's writes**: every write to `outbox.json`, `local.json` or
  `preferences.json` posts the Darwin notification
  `group.org.example.lineup.changed.<file name>` (a location outside the App Group
  container, mock mode and tests, uses a name of its own); `Outbox`, `LocalState` and
  `PreferencesStore` re-read on it and publish through their `updates()` streams. A
  suspended app does not get it, so the app reads the three stores again when its scene
  becomes active and after an App Intent ran.
- **Who flushes, and in which order**: only the app sends the outbox. A widget or
  notification extension that cannot reach the hub queues its write in the shared file,
  and that write waits for the app's next run (launch, network path, or any successful
  request). Order holds per item (`/reminders/<id>`, `/dev/prs/<id>`): a write on an
  item with a queued write waits behind it, a write on another item goes out at once.
  A first try still in flight is not ordered: a store serialises its own writes on one
  item.
- "Vider le cache" removes `Cache/` only: the outbox and `local.json` stay. Unpairing
  removes the cache, the outbox and `local.json`; `preferences.json` stays.
- What only the app reads stays out of the shared files: `DeviceSettings`, in the app's
  `UserDefaults` (`lineup.device-settings`; a throwaway suite in mock mode, previews and
  tests). It holds `today_sections`, the order of Aujourd'hui's sections and the hidden
  ones, per scope (`HubCore.TodaySectionOrder`, applied by `TodayLayout`): saved as ids, an
  id this build does not know is dropped and a section the saved order lacks shows at its
  default place.
- The PWA's local keys map to `local.json`: `sound` → preferences, `run:<guideId>`
  (valid 6 hours), `pending-logs` → the outbox, `check:<guideId>`, `cook:<guideId>`,
  `timers`.

## 6. Networking

- `actor HubClient`: base URL from the pairing (`https://<host>/hub/v1`), bearer token
  from the Keychain, `Accept-Encoding: gzip`, 20 s timeout (60 s for meal uploads).
- `Endpoint<Response>` values describe each route of `docs/hub-api.md`; requests and
  responses are the `HubCore` models. JSON uses snake_case keys and ISO 8601 dates.
- Conditional requests: `If-None-Match` from the snapshot, `If-Match` with the item's
  `rev` on note edits, `Idempotency-Key` on every creating `POST`.
- `APIError` mirrors the API's `code`s (`unauthorized`, `changedElsewhere(current)`,
  `invalid(field, detail)`, `hostUnreachable`, `upstream`, …) plus `offline`. The French
  copy for each lives in `HubDesign` (`ErrorCopy`), not in views.
- A `401` flips `AppModel.pairing` to `.revoked`, which shows the banner and stops
  background work.
- Images: `ImageStore` fetches `/images/<name>` and `/meal-photos/<name>` with the
  bearer token and stores them by name; `HubImage` is the view. `AsyncImage` is not
  used because it cannot send the header.
- `HubClientProtocol` has two implementations: the real one and `MockHubClient`, which
  serves `Tests/Fixtures`. The app starts on the mock with the launch argument
  `-HubMock 1`, which is how UI tests, previews and screenshots run without a server.
- **Mock mode and the fixtures ship in Release on purpose**: they are the demo mode for
  TestFlight and App Review, which cannot pair with a private hub. `HubAPI` depends on
  `HubFixtures`, so the fixture JSON and images are in the app bundle. The component
  gallery is different: `HubDesignGallery` is linked in every configuration (XcodeGen has
  no per-configuration package product), but `LineupApp` imports it and honours the
  `-Gallery…` arguments in Debug only.

## 7. Keychain and security

- `KeychainStore` holds the device token and the server host: service
  `org.example.lineup`, accessible after first unlock, this device only, never
  synchronised, in the shared access group so the extensions can call the API. The app
  shell decides paired or unpaired from the throwing `pairing()`: an error (a background
  launch before the first unlock, a missing entitlement) is not "unpaired". `token()`,
  which reads every error as `nil`, is for the request path only.
- **A Mac build must be signed with the team to pair.** The items live in the data
  protection keychain (`kSecUseDataProtectionKeychain`), which needs a keychain group or an
  application identifier. The default local Mac build (`LINEUP_SIGNED = NO`, ad hoc,
  `LineupMacLocal.entitlements`) has neither: checked on 2026-11-28, `SecItemAdd` from an ad
  hoc signed binary returns `errSecMissingEntitlement` (-34018). That build runs in mock
  mode only; `KeychainError.isMissingEntitlement` lets the pairing screen say "build
  non signée : impossible d’enregistrer l’appairage" instead of failing silently.
- Pairing: `hub://pair?host=&code=` (QR, link or pasted) → `POST /devices/pair` → token
  stored → first sync. Unpairing deletes the token, the cache and the local state, and
  calls `DELETE /devices/{me}`.
- `AppLock`: optional Face ID / Touch ID gate on the Pro space (LocalAuthentication),
  re-armed after 5 minutes in the background.
- Text from PRs, issues and transcripts is shown as plain text or parsed markdown with
  links disabled for third-party content. Nothing from the server is evaluated.
- Widgets mark Pro titles `privacySensitive`.

### 7.1 Deep links and universal links

- **One parser.** `DeepLink` (`Navigation/DeepLink.swift`) reads the `hub://` links of
  DESIGN §3.6 and the universal links the assistant sends,
  `https://<LINEUP_LINK_HOST>/lineup/<kind>/<rest>?<query>`: `UniversalLink.hubURL(for:host:)`
  (`HubCore`, tested in `UniversalLinkTests`) turns the second into the first, and
  `/lineup` alone is `hub://today`. The Lineup web app (`web/lineup/`, served at
  `/lineup/`) uses the same paths, so a link the assistant sends opens this app on the iPhone and
  the Mac and the web app on any other computer.
- **What is refused.** Another host (only `LINEUP_LINK_HOST`, read from Info.plist
  `LineupLinkHost`), `http`, a port other than 443, a user or password, a path outside
  `/lineup`, a kind that is not plain letters. A universal link never pairs: `/lineup/pair`
  is refused whatever its case, and anything that would read as `.pair` is dropped, so
  only `hub://pair` from the system reaches the confirmation screen (§7, `AppModel.open`).
- **Where they arrive.** `ShellRoot` takes them in `onContinueUserActivity
  (NSUserActivityTypeBrowsingWeb)` and `onOpenURL`, on both platforms, and hands them to
  `AppModel.open(_:)` like any link from outside (held during onboarding). Inside the app
  (`InAppLinks`) a universal link to a screen opens in place; any other `https` link goes
  to the browser.
- **The entitlement.** `com.apple.developer.associated-domains` = `applinks:$(LINEUP_LINK_HOST)`
  (`Config/Base.xcconfig`, default `hub.example.com`), in `Lineup.entitlements` and
  `LineupMac.entitlements`; the unsigned Mac build (`LineupMacLocal.entitlements`) has
  none, as an ad hoc signature cannot carry it. The App ID needs the Associated Domains
  capability, which automatic signing with `-allowProvisioningUpdates` adds; the server's
  `apple-app-site-association` and what to check in the developer portal are in
  `docs/hub.md` §7.

## 8. Background refresh and notifications

- **Silent push** (`content-available`): `LineupApp` refreshes the resources named in
  `hub.changed`, removes the notifications in `hub.cleared`, then reloads the widget
  timelines.
- **iOS**: `BGAppRefreshTask` (`org.example.lineup.refresh`) refreshes the overview
  and reschedules itself. **macOS**: a 5-minute timer while the app or the menu bar
  extra runs, plus `NSBackgroundActivityScheduler`.
- **Foreground**: refresh on activation when the snapshot is older than 60 seconds, and
  on pull to refresh or ⌘R (`POST /refresh`, then reload).
- **Remote notifications**: registration sends the APNs token, the environment (sandbox
  for debug builds, production for TestFlight and release) and the category preferences
  with `PUT /devices/me/push`. Categories and their actions are declared in
  `Services/Notifications`; an action runs an App Intent that calls the API without
  opening the app (Fait, Acquitter, Répondre with text input).
- **Notification Service Extension**: for an Azure DevOps notification it calls
  `GET /notifications/{n}` and replaces the generic text, unless the device hides Azure DevOps
  titles. On any failure the generic text stays.
- **Local notifications**: timers (AlarmKit when authorised, else a time-sensitive
  notification at the end instant) and workout phase changes while backgrounded. Both
  are rescheduled on pause, resume and cancel.
- **Live Activities**: started and updated locally by `WorkoutEngine` and `TimerEngine`;
  their buttons are App Intents (`LiveActivityIntent`). Countdowns use system timer
  text, so no push is needed.
- **Location** (iOS, `Services/Location/LocationService`): off by default, turned on in
  Réglages › Appareils › Position. `CLLocationManager` significant location changes and
  region monitoring over the hub's zones (`GET /location/zones`, 20 at most) only, never
  continuous updates: both relaunch the app in the background, which sends `PUT /location`
  or `POST /location/transitions` and goes back to sleep. The toggle asks When in use, then
  "Toujours" (`NSLocationWhenInUseUsageDescription`,
  `NSLocationAlwaysAndWhenInUseUsageDescription` and the `location` background mode in
  `App/iOS/Info.plist`; nothing in the entitlements); turning it off calls
  `DELETE /location`. `DeviceSettings.shareLocation` holds the choice, app-only.
  Every report goes through `HubCore.LocationOutbox`, kept in the app's defaults: a
  failed one stays queued and is sent again at the next event, when the app becomes
  active, or after 30 s to 15 min while it runs (a `422` is dropped), each flush under a
  background task. Crossings come from region states (`didDetermineState`, compared with
  the state last seen per zone, the first one only recorded), and a region already
  monitored with the same centre and radius is never registered again, which would reset
  its state. A fix not newer than the last one sent (the cached fix iOS hands out when
  monitoring starts) is not sent. That cached fix can be hours old and significant changes
  stay silent until the iPhone moves several hundred metres, so whenever the app comes to
  the front (at most every 5 minutes) it asks for one current fix (`requestLocation()`,
  sent with `source: "manual"`). Réglages shows the last success, the count waiting and
  the failure, with « Réessayer ».
  The Lieux tab (iPhone) and sidebar item (Mac), and Réglages › Appareils › Lieux
  surveillés (`Features/Settings/PlacesSettings`, iOS and macOS; the tab puts the
  Position section of Réglages › Appareils, `LocationSharingSection`, above it) list the
  zones with the tasks waiting for each, add, change and delete the app's own places (a
  map to move under the pin, a radius) and the tasks (arriving or leaving, one place or
  several, title, what the assistant does), and start a task at once to try it (`/location/zones`, `/location/tasks`, `POST /location/tasks/{id}/run`). Each row has
  its switch (`PUT /location/tasks/{id}/enabled`, flipped at once and put back when the hub
  refuses); a task of several places shows under each. The hub's departure check
  (`builtin`) sits under home with its switch only. After a change of the places the
  iPhone re-reads the zones it watches.
- **the assistant** (the the assistant tab on iPhone and sidebar item on Mac, `AssistantHome`, and Réglages › the assistant,
  iOS and macOS, a section of its own between Perso and Sécurité): three screens that read
  and write the hub directly, like Lieux surveillés, with no store and no cache. `Features/Settings/FollowUpsSettings` (Relances,
  `/followups` and `/followups/settings`: the switch, the default wait, each follow-up with
  its status, its day moved, or dropped), `SentinelSettings` (Sentinelle, `/sentinel` and
  `/sentinel/devices`: the rules' switches and what each lacks, the latest alerts read
  only, the devices marked known or unknown, renamed or forgotten) and
  `ApprovalsSettings` (Autorisations, `/autonomy`: the switch and threshold, the grants
  revoked, what is counted, declined patterns granted with an `Idempotency-Key`). Models in
  `HubCore/Models/FollowUps.swift`, `Sentinel.swift`, `Autonomy.swift`; routes in
  `Routes.FollowUps`, `Routes.Sentinel`, `Routes.Autonomy`; the mock in
  `MockServer+Assistant.swift`. Switches and steppers answer at once and are put back on a
  refusal. Names, subjects, device names and the rules' folder names come from outside and
  are shown with `Text(String)`, never as Markdown. `AssistantErrorRow` says « off on the hub »
  for a `404` or `503 disabled`, and words `409 closed`, `409 too_many`, `503 storage` and
  a `422` in French. `-SettingsOpen followups|sentinel|approvals` opens one in mock mode.
- **Audio**: `AVAudioSession` category `.playback` with `.duckOthers` while a workout
  runs; `AVSpeechSynthesizer` for cues; Core Haptics for patterns.

## 9. Commands

Requirements: Xcode 27.2 at `/Applications/Xcode.app`, `brew install xcodegen`.

**Every `xcodebuild`, `xcrun` and `swift` command runs with
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.** Another Xcode may be the
selected one on this Mac, and an app built with an SDK older than 27.1 does not get the
iPhone Duo's system layout. Export it once per shell; the blocks below assume it.

Everything is done from the command line. Nobody is at the Mac during an agent's run:
no Device Hub window, no Simulator window, no screen recording permission.

### 9.1 Build and test

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd apple                                   # in the agent's own worktree
DD="$PWD/build/DerivedData"                # per worktree, so per agent; gitignored

# Logic, API client, cache and design tokens, on the Mac, no simulator
swift test --package-path Packages/HubKit

# Generate the Xcode project (never commit Lineup.xcodeproj)
xcodegen generate

# iOS (Simulator) and macOS
xcodebuild -project Lineup.xcodeproj -scheme Lineup-iOS \
  -destination "platform=iOS Simulator,id=$DUO" -derivedDataPath "$DD" build
xcodebuild -project Lineup.xcodeproj -scheme Lineup-macOS \
  -destination 'platform=macOS' -derivedDataPath "$DD" build
```

- **DerivedData is `<worktree>/apple/build/DerivedData`**, always passed with
  `-derivedDataPath`. Agents work in parallel, each in its own worktree: a shared
  DerivedData would make them overwrite each other's build. The built apps are
  `$DD/Build/Products/Debug-iphonesimulator/Lineup.app` and
  `$DD/Build/Products/Debug/Lineup.app`.
- `apple/build/` is in `.gitignore` (and so is the generated `apple/Lineup.xcodeproj`).
  An agent deletes its `DerivedData` when it finishes; it is several gigabytes.
- Disk: if `df -h /System/Volumes/Data` shows under 8 GB free, stop building and report.

### 9.2 Simulators

Two device types matter, both on the iOS 27.2 runtime:

| Role | Device | How an agent gets one |
|---|---|---|
| iPhone Duo, both layouts | "iPhone Duo", base simulator `5283BDD0-6488-4F58-91F5-32267BFBBC6D` | `xcrun simctl clone 5283BDD0-6488-4F58-91F5-32267BFBBC6D lineup-<id>` |
| A plain iPhone, to check nothing depends on the Duo | "iPhone 18 Pro" | `xcrun simctl create lineup-<id>-18pro "iPhone 18 Pro" com.apple.CoreSimulator.SimRuntime.iOS-27-2` |

An agent never boots the base simulator or another agent's: it clones, uses its clone
by UDID, and deletes it at the end (`xcrun simctl shutdown <udid>; xcrun simctl delete
<udid>`). `clone` prints the new UDID; keep it in `$DUO`. The first boot of a clone
takes about 30 seconds (`xcrun simctl bootstatus "$DUO" -b` waits for it and may print
"Data Migration Failed": the clone works anyway).

```sh
DUO=$(xcrun simctl clone 5283BDD0-6488-4F58-91F5-32267BFBBC6D lineup-a9)
xcrun simctl boot "$DUO"; xcrun simctl bootstatus "$DUO" -b
xcrun simctl install "$DUO" "$DD/Build/Products/Debug-iphonesimulator/Lineup.app"
xcrun simctl launch "$DUO" org.example.lineup -HubMock 1
```

`-HubMock 1` starts the app on `MockHubClient` (§6). A screen deep in the app is
reached with the launch arguments the shell reads in mock mode, since nothing can tap
from the command line: `-HubRoute <deep link>` to start on a route
(`-HubRoute hub://pr/widgets-412-117f2240`, the ids are the fixtures'), `-HubSheet <name>`
to start with a sheet presented, `-HubFeature <name>` for a feature's list. Do not use
`xcrun simctl openurl`: on this runtime it raises a system "Open in Lineup?" prompt that
nothing can confirm without a tap, and that stays over every later capture.
The mock moves its fixtures to the real now by default, so ages and "today" depend on
the hour of the run; screenshots meant to be compared add `-HubMockClock fixed`
(Thursday 26 November 2026, 15:30 in Paris). The error states of DESIGN §10 come from
`-HubMockScenario offline|failing|unpaired|empty`, or per route from `-HubMockFail` with
an optional API code or bare status per pattern:
`-HubMockFail "PUT /reminders/*=changed_elsewhere,POST /meals=too_large,GET /dev=rate_limited,GET /overview=503"`
(no code means `502 upstream`; an injected `changed_elsewhere` carries the item as it is
now). An unknown mock value, a key with no value and a key in the wrong case
(`-hubmock`) are logged and ignored.

### 9.3 Folded and unfolded on the iPhone Duo simulator

What was found on 2026-11-27 (Xcode 27.2, `simctl` and `devicectl`):

- The Duo simulator has two built-in displays: **display 1** (`LCD`, 1398 × 2034 px,
  the cover display) and **display 3** (`LCD-1`, 2007 × 2853 px, the inner display).
  `xcrun simctl io "$DUO" enumerate` and `xcrun devicectl device info displays
  --device "$DUO"` list them.
- **A clone boots folded**: display 1 is the active one and display 3 stays black.
- **There is no command to fold or unfold.** `simctl` has no fold, pose or hinge
  subcommand; `simctl io … screenConfig --display=3 power on` turns the panel on
  without moving the system to it (and leaves the simulator hung until it is rebooted:
  do not use it); `devicectl device orientation set` only rotates; `devicectl` can
  read the hinge angle of a device but not set it. Poses are set by hand in the Device
  Hub window, which an agent does not have.
- **`simctl io … screenshot` needs `--display`** on this device. Without it the command
  fails with "Cannot choose between 2 displays".

So the two layouts are captured this way:

```sh
SHOTS="$PWD/build/screenshots/<id>"; mkdir -p "$SHOTS"

# FOLDED: the real cover display of the Duo clone
xcrun simctl ui "$DUO" appearance light        # or dark
xcrun simctl io "$DUO" screenshot --display=1 "$SHOTS/today-folded-light.png"

# UNFOLDED (stand-in): a resizable app session at the size of the inner display.
# It moves the frontmost app to the simulator's "Resizable" display (display 5)
# and keeps running until it is interrupted.
xcrun devicectl device appResize start --device "$DUO" --preferred-size 626x890 &
RESIZE=$!; sleep 7
xcrun simctl io "$DUO" screenshot --display=5 "$SHOTS/today-unfolded-light.png"
kill -INT $RESIZE; sleep 2                     # the app goes back to the cover display

# UNFOLDED, landscape: the two-pane layout. Start a new session at that size.
xcrun devicectl device appResize start --device "$DUO" --preferred-size 890x626 &
RESIZE=$!; sleep 7
xcrun simctl io "$DUO" screenshot --display=5 "$SHOTS/today-unfolded-landscape-light.png"
kill -INT $RESIZE; sleep 2
```

- The app must be in the foreground before `appResize start`, which otherwise fails
  with "There is no foreground application to move to the resizable display". Launch,
  wait a few seconds, then start the session.
- Start a new session for each size. `appResize set` on a running session gave a
  screenshot of the wrong size.
- The expected sizes are 1398 × 2034 px (folded), 1878 × 2670 px (unfolded) and
  2670 × 1878 px (unfolded, landscape); check them with `sips -g pixelWidth -g
  pixelHeight`. A black or wrongly sized picture is a failed capture, not a result.
- **What the stand-in is and is not.** It gives the app the inner display's size and
  the system's horizontal bars, and `ArrangementView` splits in landscape as it should.
  It has no status bar and no hinge, it reports a compact horizontal size class, and
  it cannot show the half-folded pose or anything the system does only on the real
  inner display. Those points are listed in DESIGN §19.6 and wait for the device.
- Text size: `xcrun simctl ui "$DUO" content_size accessibility-large` (and back to
  `large`). Dark mode: `xcrun simctl ui "$DUO" appearance dark`.
- An "iPhone 18 Pro" simulator is not a stand-in for the folded Duo: it has no side
  strip. It is used once per screen to check the plain iPhone layout
  (`xcrun simctl io <udid> screenshot <file>`, no `--display` needed).

### 9.4 Mac screenshots

`screencapture` and window capture need the screen recording permission, which nobody
can grant during a run. The Mac app is captured from a test target instead.

- `SnapshotTests/MacSnapshots` is a unit-test bundle hosted by `Lineup-macOS`. For each
  screen it builds the same root view the app shows (sidebar, list, detail, on
  `MockHubClient`), renders it with `MacSnapshot` at 1280 × 800 pt, scale 2, in the
  light and the dark colour scheme, and adds the PNG to the test as an attachment
  named `<screen>-mac-<light|dark>.png`.
- The app is sandboxed, so the test cannot write into the worktree. The pictures are
  taken out of the result bundle:

```sh
rm -rf "$PWD/build/mac-snapshots.xcresult"
xcodebuild -project Lineup.xcodeproj -scheme Lineup-macOS-Snapshots \
  -destination 'platform=macOS' -derivedDataPath "$DD" \
  -resultBundlePath "$PWD/build/mac-snapshots.xcresult" test
xcrun xcresulttool export attachments \
  --path "$PWD/build/mac-snapshots.xcresult" --output-path "$SHOTS"
```

- The helper is `MacSnapshot.png(of:size:colorScheme:settle:)` (`HubDesignGallery`); A7
  wrote the first snapshots, so feature items only add one line per screen. It throws
  instead of returning a doubtful picture.
- **Route, as run on 2026-11-28 (macOS 27.2).** The view is hosted in an `NSHostingView`
  inside a titled window with a unified toolbar, placed off every screen, run for
  `settle` seconds (1.2 by default; scripted demos pass more), then read back from the
  window server with `CGWindowListCreateImage` for that one window. An app may always
  read its own windows, so no permission is needed; the Swift overlay marks the function
  unavailable, so the helper loads the C symbol, and throws `compositorUnavailable` if a
  later macOS drops it. `ImageRenderer` (`route: .imageRenderer`) and
  `cacheDisplay(in:to:)` were dropped for screens: they leave the glass and vibrant layers
  blank, which gave a white pill for the selected toolbar segment, a white strip above the
  sidebar in dark and an empty white sidebar.
- **Known artifact: the window is drawn as a background window.** An unattended run cannot
  activate the app while another app is frontmost (cooperative activation since macOS 14:
  `activate()`, `activate(ignoringOtherApps:)` and `NSRunningApplication.activate` are all
  refused), so the window never becomes key. Traffic lights are grey, the selected
  sidebar row and the selected segment are grey instead of tinted, and a prominent button
  takes the system's inactive look. That is also how the Mac app looks most of the day
  beside other apps, so a screen must read well in it. Tests that are run by someone at
  the Mac can pass `requireKeyWindow: true` to get the active look or a failure.
- The gallery test opens each page on each of its anchors and fails when two anchors of a
  page give the same picture. Pages that are lists start at the anchor's group instead of
  scrolling to it (a list's scroll does not reliably take effect before the capture).

### 9.5 Where screenshots go, and what is required

`<worktree>/apple/build/screenshots/<agent id>/<screen>-<folded|unfolded|mac>-<light|dark>.png`
(`-unfolded-landscape-` for the two-pane layout, and a `-ax` suffix for the large text
size). Every screen an item adds is captured folded, unfolded and on the Mac, in light
and dark, and the agent looks at each picture before calling the screen done.

### 9.6 CI and release

CI: the `build` job in `.github/workflows/apple.yml`, triggered only by changes under
`apple/`, runs `swift test`, `xcodegen generate` and the two `xcodebuild … build`
commands. It runs on a self-hosted runner on Sam's Mac (label `mac-xcode`, installed in
`~/actions-runner/intelligent-home-agent` as a login service, that computer only), with that Mac's
Xcode and xcodegen: GitHub's macOS minutes cost ten times Linux ones. A run waits while
the Mac sleeps.

TestFlight builds come from Xcode Cloud (25 compute hours a month come with the developer
membership): the workflow "TestFlight" archives `Lineup-iOS` on `main` when the app's own
code changes (`apple/App`, `apple/Extensions`, `apple/Packages/HubKit/Sources`,
`apple/project.yml`, `apple/Config`), or when started by hand, and hands the build to
TestFlight's internal testers. `ci_scripts/ci_post_clone.sh` makes what the repository does
not hold: it installs XcodeGen, writes `Config/Signing.xcconfig` with the team (the
workflow's secret environment variable `LINEUP_TEAM_ID`), generates the
project and copies HubKit's `Package.resolved` into it, since Xcode Cloud resolves no package
by itself. Signing is Xcode Cloud's own, no key lives in the repository. Build numbers are
set by Xcode Cloud and stay above the hand-made ones (`yyyyMMddHHmm`). A build made by hand
keeps its `.xcarchive` in `~/Library/Developer/Xcode/Archives` for the crash reports.

The testers' "What to test" comes from `apple/TestFlight/WhatToTest.fr-FR.txt` (Xcode Cloud
reads `TestFlight/` next to the project). Every pull request that changes the paths above
adds a short French line at its top, under the day, newest first, and drops the oldest
lines to stay under 1,000 bytes (TestFlight drops longer notes): the `testflight-notes` job
of `.github/workflows/apple.yml` fails otherwise. The same text will feed the App Store's
"What's New" once the app is published.

## 10. Coding conventions

- English everywhere in code, comments, commits and docs. French only in user-facing
  strings, never typed inline in a view. Plurals use the catalog.
- **One string table per feature.** `Features/<X>/` owns `<X>.xcstrings`
  (`Features/Reminders/Reminders.xcstrings`, `Features/Knowledge/Knowledge.xcstrings`)
  and reads it with `String(localized: "reminders.empty", table: "Reminders")`, or
  `Text("reminders.empty", tableName: "Reminders")`. Keys are lower-case, dotted, and
  start with the feature's name. A feature agent edits its own table only, so two
  agents never merge the same catalog. `HubDesign/Common.xcstrings` (table `Common`,
  in the package's bundle) holds only what several features share: the status words,
  "Annuler", "Enregistrer", "Réessayer", relative ages, and `ErrorCopy`. It is written
  by A6 and closed after A7; a feature that misses a shared word keeps it in its own
  table and says so in its report. Extensions have their own tables
  (`Widgets.xcstrings`, `NotificationService.xcstrings`). `HubCore/Resources/Core.xcstrings`
  (table `Core`, written by A3) holds the words of the ported logic (durations, phases,
  efforts, feelings, moments, day titles); it is read through a wrapper, so every entry is
  marked `"extractionState": "manual"`, and `Package.swift` carries
  `defaultLocalization: "fr"` and `resources: [.process("Resources")]` on `HubCore`.
- Duo APIs (`ArrangementView`, `toolbarVerticalEdge`, `toolbarVerticalBehavior`,
  `presentationPlacement`, `axisBehavior`) exist from iOS 27.1 while the deployment
  target is 27.0. They are used behind `#available(iOS 27.1, *)` in `HubDesign` only
  (`AdaptivePanes`, the `ScopePicker` placement, `inspectorSheet()`); a feature view
  never writes the check itself.
- A screen that lays itself out from its own size reads it through `MeasuredWidth` and
  `.measuresWidth(_:)` (`HubDesign`): the width alone, a gap around each breakpoint, applied
  after the layout pass and held while it keeps flipping. Never `onGeometryChange` into the
  screen's own state, nor a width compared with the height: on the unfolded Duo the height
  moves with the bars, and the layout then loops until the watchdog kills the app.
  `LayoutLoopsGuardTests` fails on a new `onGeometryChange` outside its short list.
- Comments only where the logic is hard to follow. Types and functions explain
  themselves.
- No colour literal, font size or spacing number in a feature view: use `HubDesign`
  tokens (`Color.hub.tint`, `Font.hub.rowTitle`, `Spacing.m`). SF Symbols only.
- Views are small and take values, not stores, below the screen level. Every screen has
  a preview built on `MockHubClient` fixtures, in light and dark.
- Every toolbar item is a `Label` with a title and an SF Symbol, in a semantic
  placement, so the system can move it into the Duo's side strip (DESIGN §19.2).
- Every interactive element has an accessibility label; rows expose their swipe actions
  as accessibility custom actions; text uses system text styles only.
- `HubCore` has no `import SwiftUI`, `HubAPI` no `import HubStore`. Dependencies point
  one way: `HubDesign → HubCore`; `HubAPI → HubCore`; `HubStore → HubCore, HubAPI`;
  `HubIntents → all four`; app and extensions → everything.
- Concurrency: UI state on `@MainActor`; `HubClient`, `CacheStore`, `Outbox` are actors;
  models are `Sendable` structs. No completion handlers, no Combine.
- Tests: every ported `plan.js` function keeps its JavaScript test cases; every model
  decodes its fixture; every store has a test with the mock client (cached, fresh,
  failed, offline write).
- Commits: Conventional Commits, scope `hub` (`feat(hub): workout runner`). Branches:
  `feat/hub/<short-description>`.

## 11. Build items: app track

Ordered. Each item is sized for one agent and lives mostly in the folder shown. Items
A1 to A7 are the foundation: A1 first, then A2 to A6 in parallel, then A7 (the shell).
After A7, the feature items A8 to A16 and A24 are independent of each other and run
together as the feature wave, each in its own folder and its own string table (§4.1,
§10); A17 to A22 build on them. Every item ends with `swift test` green, both
`xcodebuild … build` commands green, and screenshots of any screen it adds on the
iPhone Duo folded, unfolded and on the Mac, in light and dark, plus one large text size
(§9.3 to §9.5). Every feature works on `MockHubClient` fixtures, so the app track does
not wait for the backend.

| # | Item | Folder | Delivers |
|---|---|---|---|
| A1 | Scaffold | `apple/` root, `Config/`, `Packages/HubKit/Package.swift` | `project.yml` with the names of §0 (project `Lineup`, targets `Lineup-iOS` and `Lineup-macOS`, the bundle ids and groups), xcconfigs, entitlements, empty targets that build on both platforms for iOS 27.0 and macOS 27.0, the app icon wired from `Branding/` (§3.1), the CI workflow, `.gitignore` entries for `apple/build/` and the generated `apple/Lineup.xcodeproj` |
| A2 | Models and fixtures | `HubCore/Models`, `Tests/Fixtures` | Codable types for every object of `docs/hub-api.md`, one fixture per response, decode tests, `Space`, `WaitingCode`, `Attention` |
| A3 | Ported logic | `HubCore/Workout`, `Meals`, `Time`, `Timers` | `timeline`, `estimate`, `roundsDone`, `draftLog`, `plannedLog`, `finalLog`, `setEffort`, `tapRound`, `effortWord`, `effortHue`, `defaultMoment`, `gauge`, `weekStart`, `startedAt`, duration and clock formatters, feelings, quick notes, moments, timer rules; tests ported from the PWA |
| A4 | API client | `HubAPI` | `HubClient`, endpoints for every route, ETag, `If-Match`, idempotency keys, `APIError`, `MockHubClient` |
| A5 | Store layer | `HubStore` | `CacheStore`, `Outbox`, `KeychainStore`, `Preferences`, `LocalState`, `ImageStore`, retention; tests on a temporary directory |
| A6 | Design system | `HubDesign` | Asset catalog with every token of DESIGN §12, fonts, spacing, `ItemRow`, `StatusGlyph`, `SpaceMarker`, `ScopePicker`, `Chip`, `FreshnessChip`, `SourceBanner`, `UndoToast`, `SkeletonRow`, `EmptyState`, `MarkdownText`, `HubImage`, `AdaptivePanes` and the other Duo helpers behind their availability check (DESIGN §19.3), `Common.xcstrings` and `ErrorCopy`, the Mac snapshot helper (§9.4); a component gallery preview |
| A7 | App shell and pairing | `App/Shared` (root, `Navigation`, `Stores`, `Features/Onboarding`, one `…Feature.swift` per feature folder), `App/iOS`, `App/macOS`, `SnapshotTests/MacSnapshots` | `AppModel`, the router with its per-tab paths and pane selection, **every** route, deep link, tab, hub row and sidebar entry of the app with a `FeaturePlaceholder` per feature (§4.1), every store's skeleton on the mock, scope, onboarding and pairing, the unpaired banner, the Settings shell, the mock-mode launch arguments `-HubRoute` and `-HubSheet` (§9.2), the first Mac snapshots. Done when the placeholder app can be walked and captured folded, unfolded and on the Mac |
| A8 | Aujourd'hui | `Features/Today` | The sentence, the sections and their order per device ("Réorganiser les sections"), `PersoHero`, "Tout voir", per-source failure rows (DESIGN §5, §7.1) |
| A9 | Dev activity | `Features/Dev` | PR list and detail, review requests, pipelines and run detail, issues, ack / park / "Confier à Claude" sheets, host-action dialogs, Azure DevOps handling (DESIGN §6.1 to §6.4) |
| A10 | Rappels | `Features/Reminders` | List, detail, form with custom repeat and times, done / snooze / stop / restore / delete with undo (DESIGN §6.5) |
| A11 | Handoffs and the assistant tasks | `Features/Handoffs`, `Features/Tasks` | Lists, detail with markdown, edit, reply composer, new handoff, guarded delete, tasks (DESIGN §6.6, §7.11) |
| A12 | Sessions | `Features/Sessions` | List with filters, search with snippets, transcript with paging, outline, find, sub-agents (DESIGN §6.7) |
| A13 | Sport | `Features/Sport` | Sport home, programme, exercise sheet, Historique, `WeekStrip`, `LogCard`, log form with `RoundPicker` and effort pills (DESIGN §7.2, §7.5, §7.6) |
| A14 | Runner and Bilan | `Features/Runner`, `Services/WorkoutEngine`, `AudioCues`, `Speech`, `Haptics` | `PhaseRing`, controls, cues, `EffortBar` and sheet, persistence and resume, Bilan with the "À noter" queue, landscape and Mac window (DESIGN §7.3, §7.4) |
| A15 | Recipes, stepper, timers | `Features/Recipes`, `Features/Timers`, `Services/TimerEngine`, `App/iOS/NowBar` | Lists, overview with checklist, cooking stepper, timer engine with alarms, Minuteurs sheet, free timers, the Now bar (DESIGN §7.7 to §7.9) |
| A16 | Journal alimentaire | `Features/Meals` | Day screen, `BandGauge`, `MealCard`, estimate states, meal sheet with camera and resize, edit, estimate correction, calendar, 7-day strip, photo viewer (DESIGN §7.10) |
| A17 | Recherche, palette, keyboard | `Features/Search`, `App/macOS/Commands`, `CommandPalettePanel` | The search tab, the palette engine with verbs and reminder parsing, the Mac key map and menus (DESIGN §3.4, §3.5, §8) |
| A18 | Notifications | `Services/Notifications`, `Extensions/NotificationService` | APNs registration, categories and actions, the Azure DevOps service extension, silent push handling, badge (DESIGN §11.1) |
| A19 | Intents, widgets, controls | `HubIntents`, `Extensions/Widgets` | App Intents and entities, the widgets and Lock Screen accessories, controls, Spotlight indexing, the Focus filter (DESIGN §11.3, §11.4) |
| A20 | Live Activities | `Extensions/Widgets/LiveActivities` | `WorkoutActivity` and `TimersActivity` with their intents and Dynamic Island layouts (DESIGN §11.2) |
| A21 | Menu bar extra | `App/macOS/MenuBarExtra` | Icon with tone, popover, quick add, global hotkey (DESIGN §11.5) |
| A22 | Réglages complete | `Features/Settings`, `Services/AppLock`, `BackgroundRefresh` | Every settings section, the outbox screen, devices, Face ID lock, background refresh (DESIGN §9.3) |
| A23 | Quality pass | whole app | Accessibility audit (VoiceOver, AX5, Reduce Motion, contrast), the UI smoke tests, screenshots of every screen on the iPhone Duo folded and unfolded, a plain iPhone and the Mac in both appearances, the fold-in-the-middle checks of DESIGN §19.5, the list of DESIGN §19.6 for Sam's device, TestFlight build notes |
| A24 | Savoir | `Features/Knowledge` (details below) | The knowledge map, Liste and the fiche of DESIGN §7.12 on `MockHubClient`: models and fixtures, the scene logic in `HubCore/Knowledge`, the three endpoints, the cache keys, the tokens and components, the RealityKit map, search, filters, states, the three layouts |

### A24. Savoir

One agent, in the feature wave after A7, beside A8 to A16. Folder
`App/Shared/Features/Knowledge/`, plus:

- `HubCore/Models/Knowledge.swift` (`KBGraph`, `KBNode`, `KBCluster`, `KBNote`,
  `NoteRef`, `KBSearchHit`) and `Tests/Fixtures/kb-graph.json`, `kb-note.json` (a
  generated synthetic graph of 262 invented notes in 11 groups; never real notes). The
  search answers are computed by `MockHubClient` from that graph, and the 2,000-note
  graph of the performance check is generated inside its test, so neither is a file;
- `HubCore/Knowledge/` (no RealityKit, no SwiftUI, all unit-tested): `OrbitRig`
  (pivot, distance, yaw, pitch, clamps, fit-to-points, fly-to interpolation, zoom
  toward a screen point), `Projection`, `Picking` (nearest node within 22 pt),
  `LabelPlanner` (tiers, priorities, collision rejection, the 40-label cap), `FogRamp`,
  `KBFilter` (space, type, folder, topic, expired, text match ignoring accents);
- `HubAPI`: the three endpoints of `docs/hub-api.md` §14.3 to §14.5, their `MockHubClient`
  answers;
- `HubStore`: snapshot keys `kb-graph`, `kb-note-<id>`, the neighbour prefetch;
- `HubDesign`: the `map.*` and `kb.*` tokens with all variants, `NoteCard`, `NoteRow`,
  `TypeGlyph`, `MapLegend`, `MapLabel`, `MapControls`;
- `Features/Knowledge/`: `Knowledge.xcstrings` (every string of DESIGN §7.12),
  `KnowledgeStore` (`Loadable<KBGraph>`, selection, visited trail, filters, search),
  `KnowledgeScreen` (iPhone sheet layout, the two-pane layout through `AdaptivePanes`,
  Mac list + map + inspector), `GraphMapView` (RealityKit scene, edges as
  `LowLevelMesh`, halos, fog tiers, label overlay, gestures, render on demand),
  `NoteListView`, `KnowledgeFilters`.

Outside its folder A24 adds files only where no other feature item works in the wave:
its models, fixtures and endpoints, `HubCore/Knowledge/`, its tokens and components.
The route, the `hub://note/<id>` link, the "Savoir" rows of the two hubs and the
sidebar item already exist from A7 (§4.1). The "Fiches" group in Recherche and the
palette, and the Mac key and menu additions of DESIGN §7.12.6, belong to A17's files:
they land with A17, or as a follow-up that A24 names in its report.

Order inside the item: (1) half-day spike: 2,000 spheres, a line `LowLevelMesh` and
CPU fog in a bare `RealityView` on an iPhone simulator and a Mac, to confirm the
renderer or switch to the Metal fallback behind `GraphRenderer`; (2)
`HubCore/Knowledge` with tests; (3) Liste and the fiche (useful alone, and the
accessible path); (4) the map; (5) search, filters, states; (6) the three layouts and
the keyboard.

Dependencies:

- **A1** scaffold; **A2** model and fixture conventions; **A4** `HubClient`, `Endpoint`,
  `MockHubClient`; **A5** `CacheStore` and retention; **A7** `AppModel`, router, deep
  links, tab and split views, scope: all required.
- **A6** design system: required (`ItemRow`, `SpaceMarker`, `Chip`, `FreshnessChip`,
  `SourceBanner`, `SkeletonRow`, `EmptyState`, `MarkdownText`, `AdaptivePanes`, the
  asset catalog the new tokens are added to). `MarkdownText` needs one extension here:
  turning `[[name]]` and `[[name|alias]]` into in-app links.
- **A3** not needed. **A17** (Recherche, palette, key map) and **A22** (Pro lock):
  soft. If they are not merged, the "Fiches" search group, the menu entries and the
  lock behaviour land as a follow-up, and A24 says so in its report.
- **B15** is not needed to build or test: everything runs on `MockHubClient`. It is
  needed only for the final check against the real server.

Done when: `swift test` green (rig maths, picking, label planner, filters, decoding,
the store with the mock: cached, fresh, failed, offline); both `xcodebuild … build`
commands green; screenshots of Carte, Liste and a fiche on the iPhone Duo folded and
unfolded (light, dark, one large text size), in the two-pane layout and on the Mac; a
VoiceOver pass of Liste, the fiche and the map's adjustable element; a frame-time
capture with the 2,000-note fixture meeting the budget of DESIGN §7.12.4; Reduce Motion
and Increase Contrast checked. The frame-time capture and the VoiceOver pass need a
person or a device: when nobody is there, A24 reports them as not done.

## 12. Build items: backend track (intelligent-home-agent)

Ordered. Flat modules in `src/intelligent_home_agent/`, tests in `tests/test_hub_*.py`, each item
ends with `ruff check .`, `ruff format --check .` and `pytest -q` green. No item changes
production by itself: Doppler values, the GitHub webhook and deploys wait for a yes.

| # | Item | Files | Delivers |
|---|---|---|---|
| B1 | Devices and auth | `hub_store.py`, `hub.py`, `config.py`, `main.py` | `data/hub/hub.sqlite` (devices, pairing codes, idempotency keys), token hashing, `require_device` with kinds, pairing and device routes, the error envelope, `hub_router` wired in `main.py`, settings and `.env.example` |
| B2 | Shared note model and `space_of` | `claude_notes_model.py`, `hub_space.py`, `claude_notes_app.py` | Parsing and serialising helpers moved out of the path-token router (behaviour unchanged, existing tests still pass), `space_of` with its table of tests, `GET`/`PUT /settings`, and the one-time `space:` pass over the existing reminders as a script that defaults to a dry run and is **not run** (DESIGN §18) |
| B3 | Config-repo cache | `hub_cache.py`, `tools/assistant_notes.py` | `list_paths`, full read, poll, `cache.json`, `rev` per file, freshness (`sources`), `POST /refresh`, background task in `lifespan` |
| B4 | Guides, logs, meals under device auth | `hub_guides.py` | The routes of API §9 over `GuideStore` and `MealStore`, `tz` / `local_day` / `local_time`, images, idempotency keys, ETag helper |
| B5 | Reminders | `hub_notes.py` | API §6.1: list with `state`, `next`, `past`; create and update with `times` and `space`; done, snooze, restore, delete; `If-Match` and the one-retry write |
| B6 | Handoffs and tasks | `hub_notes.py` | API §6.2 and §6.3: done, cancel, restore, reply, `waits_for_you`, `draft` with sanitising, tasks list, skip, cancel |
| B7 | Dev activity read and sync writes | `hub_prs.py`, `hub_dev.py` | The pr-watch rules as pure functions (waiting, attention, ack validity, merge order, CI summary) tested against `pr_watch.py status` samples; `GET /dev`, build steps, the writes of API §7.2 |
| B8 | Overview | `hub_overview.py` | `GET /overview` with severity order, counts, today block, recent sessions |
| B9 | Sessions | `hub_sessions.py` | `sessions.sqlite` (WAL, FTS5), ingest with offsets, gap and reset, server-side redaction (`redaction.py`, the rules H1 carries byte for byte, `tests/test_redaction.py` and its corpus `tests/fixtures/redaction/`), list, facets, messages with folding, search, `PUT /sessions/open` |
| B10 | GitHub webhook | `hub_webhook.py` | Signature check, delivery dedupe, debounce, path-scoped refresh, old/new diff into events |
| B11 | APNs | `hub_apns.py`, `hub_push.py`, `pyproject.toml` | ES256 token with `cryptography`, HTTP/2 client (`httpx[http2]`), push registration, the event table of API §11.3, the reminder-due minute check, `GET /notifications/{n}`, silent pushes |
| B12 | GitHub host actions and live refresh | `hub_github.py` | Approve, merge, rerun behind `HUB_GITHUB_ACTIONS`; a GitHub-only refresh that updates the PR records as computer `assistant` |
| B13 | Meal estimate routes and exercise history | `meals.py`, `hub_guides.py` | `POST` and `PUT /meals/{id}/estimate`, `GET /exercises/history` |
| B14 | Docs and operations | `docs/hub.md`, `README.md`, `.env.example` | Operator notes: pairing the first device, Doppler keys, webhook setup, APNs key, backup of `data/hub`, the pairing agent tool so the assistant can send a `hub://pair` link |
| B15 | Knowledge graph: kb layout and hub routes | Part 1, public kit: `skills/kb/package/src/kb/layout.py`, `graph.py`, `server.py`, `cli.py`. Part 2, intelligent-home-agent: `hub_kb.py`, `hub_space.py`, `hub.py`, `config.py`, `.env.example`, `docker-compose.yml`, `tests/test_hub_kb.py` | The graph with its 3D layout and groups in kb, and the three `/kb` routes of API §14 (details below) |

Dependencies: B1 first; B2 and B3 before B5 to B8, B10 and B11; B9 needs only B1; B4
needs only B1 (and the meals branch merged for editing); B15 needs B1 and B2.

### B15. Knowledge graph

Two parts in this order, one agent. If it proves too large, part 1 can be handed off
as its own item: the seam between the two is the kb graph shape of API §14.2.

| Part | Where | Delivers |
|---|---|---|
| **1. kb** | Public kit, `skills/kb/package/src/kb/`: new `layout.py`; `graph.py`, `server.py`, `cli.py`; tests in the package | `layout.py` (neighbour graph, PCA start, full and incremental force layout, normalisation, deterministic k-means with stable ids, group labels; `numpy` only). `kb graph --json`. `GET /graph` with `ETag` / `If-None-Match`. `graph.json` and `layout.json` written by the refresh thread when note hashes change. `extra`, `root`, `rel_path`, `degree`, `weight` on nodes. Tests with the `hash` embedder: determinism (same input, same bytes), the stability bound of API §14.2, the no-vector fallback, dissolved small groups, the route's 304 |
| **2. hub** | intelligent-home-agent: new `src/intelligent_home_agent/hub_kb.py`; small edits to `hub_space.py`, `hub.py` (router), `config.py`, `.env.example`, `docker-compose.yml` (kit pin); `tests/test_hub_kb.py` | The three routes of API §14.3 to §14.5, the kb client with timeouts, the stored copy and 60 s revalidation, `space_of("note", …)` with its table of tests, the two topic lists in `GET`/`PUT /settings`, `sources.kb`, the `kb` source of `POST /refresh`, id validation, path stripping, the error cases of API §14.6. Tests run against a fake kb server; fixtures are synthetic (invented notes only, never a real note) |

Dependencies on the other backend items:

- **B1** (devices and auth): required. `require_device` with kinds, the error envelope,
  `hub_router`.
- **B2** (`space_of`, settings): required for the `space` field and the topic lists.
- **B3** (config-repo cache): soft. Only its `sources` / `POST /refresh` plumbing is
  reused; B15 does not read the config repo through it. If B3 is not merged yet, B15
  ships `sources.kb` on its own routes and the `/refresh` hook lands as a follow-up.
- **B4**: reuse its ETag helper when present, else a local one of ten lines.
- Does not need B5 to B14.

Done when: `ruff check .`, `ruff format --check .` and `pytest -q` are green in
intelligent-home-agent; the kit package's tests are green; `kb graph --json` was run on the Mac
against the real index and the result was looked at (group count, no overlap pile,
positions stable across two runs) before any deploy.

Gates that wait for Sam's yes (the item changes no production by itself): pushing
part 1 to the public kit (and its Azure DevOps mirror if that kit carries kb); enabling or
redeploying the `kb` profile on the VPS with the new pin; any Doppler value.

## 13. Build item: session upload hook

| # | Item | Files | Delivers |
|---|---|---|---|
| H1 | Session uploader | `clients/session_upload/session_upload.py`, `clients/session_upload/README.md`, `tests/test_session_upload.py` | One Python 3 script, standard library only, working on macOS, Linux and Windows (Git Bash). Subcommands: `upload` (called by the Stop hook: scans transcripts changed since the last run, converts lines as in API §8.1, redacts, gzips, posts from the stored offset, handles `409 gap`), `backfill --days N`, `open` (SessionStart / SessionEnd: `PUT /sessions/open`), `status`. State in `~/.claude/session-upload/state.json` and the token in `~/.claude/session-upload/token` (both local to each computer, never synced). It never blocks the session: 5 s budget, errors logged to a local file, exit 0. Tests cover the line conversion, redaction, offsets, the gap answer and Windows paths |

The script's source of truth is this repository. Installing it as a hook (a copy in
`~/.claude/hooks/` carried by the private sync, the Stop / SessionStart / SessionEnd
entries in `settings.json`, an uploader token per computer) changes Sam's Claude Code
setup on each computer and is done with him. It depends on backend items B1 and B9.
