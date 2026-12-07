# Releasing Lineup on the App Store

What a public release of Lineup on the App Store needs, for iOS and macOS: what is in this
folder, what the publisher does in App Store Connect, and what is already done in the code.
Building a signed copy for your own devices or TestFlight needs none of this: see
ARCHITECTURE §0 and §9.6.

## What is in this folder

| Path | What |
|---|---|
| `metadata/<locale>/*.txt` | The store texts, one file per field, in fastlane deliver's layout. French (`fr-FR`) and English (`en-US`) today; a new locale is a new folder |
| `metadata/<locale>/name_options.txt` | The store names to try, best first, each with its subtitle |
| `metadata/review_information/notes.txt` | The notes for App Review: how to use the demo mode |
| `metadata/primary_category.txt`, `secondary_category.txt`, `copyright.txt` | Productivity, Utilities, the copyright line |
| `check_metadata.py` | Checks every locale folder it finds against Apple's limits, the keywords against the name, French spacing for `fr` locales, and the words of `forbidden_words.txt` (plus a gitignored `forbidden_words.local.txt` for names you would rather not commit). `--release` also fails on a `{{PLACEHOLDER}}` left in the texts or the two pages. Run by CI (`tests/test_store_metadata.py`) |
| `forbidden_words.txt` | Third-party marks and draft words that must not reach the store |
| `privacy-labels.md` | The App Privacy answers, and why |
| `privacy-policy.md`, `support.md` | Templates of the two pages the store links to |
| `screenshots.sh`, `pick_mac_shots.py` | Take the iPhone 6.9" and Mac screenshots on sample data, headless |

Placeholders to fill before the first submission: `{{PUBLISHER}}`, `{{YEAR}}`,
`{{CONTACT_EMAIL}}`, `{{SUPPORT_URL}}`, `{{PRIVACY_POLICY_URL}}`, `{{REVIEW_CONTACT}}`,
`{{HUB_SETUP_URL}}`, `{{DATE}}`, `{{RELAY_HUB_RETENTION}}`, `{{RELAY_DEVICE_RETENTION}}`.
`python3 apple/AppStore/check_metadata.py --release` passes only once they are all gone.

## The build's identity

The store build is the generic code with the publisher's identifiers, set in
`Config/Signing.xcconfig` (gitignored) or in the Xcode Cloud environment
(`ci_scripts/ci_post_clone.sh`): `LINEUP_BUNDLE_ID`, `LINEUP_APP_GROUP`,
`LINEUP_KEYCHAIN_SERVICE`, `LINEUP_ID_PREFIX` and, for universal links, `LINEUP_LINK_HOST`
with `LINEUP_UNIVERSAL_LINKS = YES`. ARCHITECTURE §0 lists each one and what it keeps.

- The bundle id cannot change once the App Store record exists; no user sees it.
- A publisher who already had a build of their own on their devices (TestFlight, Xcode) and
  wants the store build to install over it keeping its pairing, cache, widgets and controls
  uses that build's values for all five (ARCHITECTURE §0, "Installing over an existing
  build").
- The default universal-link host is `lineup-agent.tech`. It must serve an
  `apple-app-site-association` naming the store build's team and bundle id before
  `LINEUP_UNIVERSAL_LINKS = YES` is shipped; without it, links open in Safari and the app
  still works through `lineup://`.

## In App Store Connect (by hand)

### 1. The name

The plain name "Lineup" is taken on the App Store. The store name is the first line of
`metadata/<locale>/name_options.txt` ("Lineup - Home Agent"); the home-screen name stays
"Lineup" (`CFBundleDisplayName` in `project.yml`): Apple allows a display name shorter than
the store name.

- App Store Connect > the app > **App Information** > **Name**, in each localization
  (French is the primary language: `developmentLanguage: fr`).
- A name must be unique across the whole store. If the first is refused, take the next one
  of the list, with its subtitle, and put both in `name.txt` and `subtitle.txt`.
- **Subtitle** (30 characters): `subtitle.txt`, chosen to complement the name, never repeating
  its words (the check script refuses a repeat).

### 2. App information

- **Category**: Productivity, then Utilities.
- **Age rating**: answer "None" to every content question and "No" to unrestricted web
  access (the app has no web view; links open in Safari). Expected result: 4+.
- **Content rights**: the app shows only the user's own data.
- **EU Digital Services Act**: declare whether the publisher is a trader before distributing
  in the European Union (App Store Connect > Business). A trader's address and contact are
  shown on the store page.

### 3. Pricing and availability

- Free, no in-app purchase (recommended: the app needs a server the user runs).
- Availability: every country, or France and the EU first. The interface is French only, and
  the English description says so.

### 4. App Privacy

Answer as `privacy-labels.md` says, and give the privacy policy URL once `privacy-policy.md`
is published.

### 5. Export compliance

Already declared in the binary: `ITSAppUsesNonExemptEncryption` is `NO` in
`App/iOS/Info.plist` and `App/macOS/Info.plist`. The app uses Apple's HTTPS and Keychain, and
CryptoKit only for a SHA-256, all exempt. App Store Connect then asks no encryption question
for each build.

### 6. The Mac

The Mac app has the same bundle id as the iPhone app, so it is one purchase for both
(universal purchase). In App Store Connect add the **macOS** platform to the same record
(the "+" next to the platforms), then give it its own screenshots and build.

### 7. Screenshots

| Platform | Size (portrait for iPhone) | Needed | How |
|---|---|---|---|
| iPhone 6.9" | 1320 × 2868 (or 1290 × 2796) | Yes, 1 to 10; smaller iPhones reuse them | `sh apple/AppStore/screenshots.sh` (iPhone 18 Pro Max simulator) |
| iPad | none | No: the app is iPhone only (`TARGETED_DEVICE_FAMILY: "1"`) | |
| Mac | 2560 × 1600 (also accepted: 1280 × 800, 1440 × 900, 2880 × 1800) | Yes, 1 to 10 | the same script, from the Mac snapshot tests |

The script writes to `apple/build/appstore-screenshots/` (gitignored), on the demo data.

### 8. Submit

- Version information: `metadata/<locale>/*.txt` (description, keywords, promotional text,
  what's new from `release_notes.txt`, support and privacy URLs).
- App Review information: `metadata/review_information/notes.txt`. No sign-in needed: the
  demo mode needs no account. Contact: a person who answers within a day.
- Release: manual release after approval, the first time.

## The release build in Xcode Cloud

A TestFlight workflow archives `Lineup-iOS` and hands the build to testers (ARCHITECTURE
§9.6). A store release needs a second workflow, made by hand in Xcode Cloud (Xcode >
Integrate > Manage Workflows, or App Store Connect > Xcode Cloud):

| | TestFlight | App Store |
|---|---|---|
| Start | every push to `main` touching the app | a tag `lineup/v<version>` (or by hand) |
| Archives | `Lineup-iOS` | `Lineup-iOS` **and** `Lineup-macOS`, one archive action each |
| Distribution | TestFlight internal testing | "App Store Connect" deployment, then TestFlight internal as a last check |
| Environment | `LINEUP_TEAM_ID` (secret), and the identity variables of `ci_post_clone.sh` | the same |
| Version | build number from Xcode Cloud | the same, and `MARKETING_VERSION` in `Config/Base.xcconfig` raised before tagging |
| Notes | `TestFlight/WhatToTest.fr-FR.txt` | `metadata/<locale>/release_notes.txt` |

Nothing else differs: `Config/Release.xcconfig` registers for APNs production, both builds
use the Release configuration, and Xcode Cloud signs with its cloud-managed distribution
certificate at export. The Mac archive needs `LINEUP_SIGNED = YES`, which
`ci_post_clone.sh` sets.

**Set the identity before the first run.** A workflow without `LINEUP_BUNDLE_ID` would build
the generic `org.example.lineup`, archive it for minutes, then fail at export with
"Automatic signing cannot register bundle identifier org.example.lineup".
`ci_post_clone.sh` stops such a build at once and says what to set in the workflow's
environment: `LINEUP_BUNDLE_ID`, `LINEUP_APP_GROUP`, `LINEUP_KEYCHAIN_SERVICE`,
`LINEUP_ID_PREFIX` and, optionally, `LINEUP_LINK_HOST` (what each keeps:
[ARCHITECTURE §0](../ARCHITECTURE.md#0-names)).

## Review readiness

What App Review looks at, and where the code stands. Search `App/`, `Extensions/` and
`Packages/HubKit/Sources/` again before each submission.

- **A server the reviewer does not have (guideline 2.1)**: "Essayer sans hub" on the first
  screen runs the app on the fixtures, labelled by a banner on every list, with no network
  (`HubStore/DemoMode.swift`, `AppModel.enterDemo()` / `leaveDemo()`).
- **Private API**: none (no `dlsym` in Release: the Mac snapshot helper compiles in Debug
  only; no `NSSelectorFromString`, `NSClassFromString` or private framework).
- **Debug menus**: the component gallery opens only in Debug builds. The mock's screenshot
  hooks (`-HubMock`, `-HubRoute`, `-HubTab`…) answer only to launch arguments, which a store
  user cannot pass.
- **Personal data in the demo**: the fixtures use fictional names and `example.com` hosts.
- **The assistant's name**: read from the hub (`GET /about`, "Assistant" by default), never
  built in.
- **Permissions**: every purpose string is present (camera, photos, Face ID, location when
  in use and always, AlarmKit); the background modes are explained in the review notes.
- **Account deletion (5.1.1)**: there is no account. Unpairing deletes the device's token
  and data.
- **Third-party marks (5.2)**: the store texts name none (`forbidden_words.txt`). In the app,
  "Claude" names the coding agent the user's own computers run; keep it to what it is, a
  tool the user chose, and decide before submitting whether to word it generically.
- **Language**: the interface is French only (`Locale.hub`, every catalog is `fr`).
