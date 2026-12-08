# Publishing Lineup on the App Store

The checklist for whoever submits Lineup (the iPhone and Mac app in [apple/](../apple)) to
the App Store: what was audited against Apple's rules, the texts and answers to paste into
App Store Connect, the screenshots, and the steps, in order. The build's identity and the
Xcode Cloud workflows are in [apple/AppStore/RELEASE.md](../apple/AppStore/RELEASE.md).

The store texts below are copies of the files of
[apple/AppStore/metadata](../apple/AppStore/metadata), which CI checks against Apple's
limits (`python3 apple/AppStore/check_metadata.py --release`); a test keeps the two equal.

## Before you submit

Things only the publisher can do, outside the repository:

- [ ] **Xcode Cloud, the App Store workflow**: its archive actions (`Lineup-iOS`, and
  `Lineup-macOS` for the Mac) use the distribution **"TestFlight and App Store"**. A build
  archived as "TestFlight (Internal Testing Only)" can never be submitted for review.
- [ ] **Xcode Cloud, the environment**: `LINEUP_BUNDLE_ID`, `LINEUP_APP_GROUP`,
  `LINEUP_KEYCHAIN_SERVICE`, `LINEUP_ID_PREFIX` and `LINEUP_TEAM_ID` set
  ([RELEASE.md](../apple/AppStore/RELEASE.md#the-builds-identity)), and
  **`LINEUP_ASSISTANT_NAME` empty or absent**: set, it becomes a Siri name of the app
  (`INAlternativeAppNames`) for everyone who installs the store build, and puts that name
  in the binary. The assistant's name comes from each user's hub, never from the build.
  `ci_post_clone.sh` warns when it is set.
- [ ] **The site redeployed** after this page and [privacy.md](privacy.md) and
  [support.md](support.md) are merged ([site.md](site.md#deploying-it)), so that
  `https://lineup-agent.tech/docs/privacy/`, `/docs/support/` and their `/fr/docs/` twins
  answer: App Review opens them.
- [ ] **The app in English**: the store page goes out in French and English once the
  English interface is merged, with English screenshots taken from it.
- [ ] **A test hub, optional but recommended**: the review notes offer App Review a live hub
  on request. Have one ready with fictional data and a pairing code you can make on the
  day (never your own hub).
- [ ] **The EU trader status** (Digital Services Act), in App Store Connect › Business:
  without it the app is not distributed in the European Union. A trader's address and
  contact are shown on the store page.
- [ ] **Push notifications, the one open decision**: every text here assumes no push relay
  runs for the published app, so the store build receives no push from a hub and nothing is
  collected. Turning a relay on changes these four, together and nothing else: the
  "Notifications" section of [privacy.md](privacy.md#notifications) and of its French twin;
  the App Privacy answer below, which becomes Identifiers › Device ID, not linked to the
  user, not used for tracking, for App Functionality; and `NSPrivacyCollectedDataTypes` in
  `apple/App/Shared/Resources/PrivacyInfo.xcprivacy`
  ([privacy-labels.md](../apple/AppStore/privacy-labels.md) has the details). The support
  page, the store texts and the review notes only point to the privacy policy.

## Review audit

Checked on 2026-12-08 against the [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
(last updated October 16, 2026). Search `apple/App`, `apple/Extensions` and
`apple/Packages/HubKit/Sources` again before each submission.

| Guideline | What Apple checks | Where Lineup stands |
|---|---|---|
| 2.1(a) App completeness | Full access for the reviewer: a demo account, or a fully featured demo mode, and live back-end services | No account and no back end of ours. "Try the demo" on the first screen runs the whole app on fictional data, with no network (`HubStore/DemoMode.swift`), labelled by a banner on every list. The review notes say where it is and offer a live test hub |
| 2.3.3, 2.3.8, 2.3.14 Screenshots and assets | The app in use, fit for all audiences, no misleading claims | Taken from the demo data by `apple/AppStore/screenshots.sh`: real screens, fictional people and repositories |
| 2.3.7 Name, subtitle, keywords | 30 characters, unique name, no third-party marks or other apps' names | "Lineup" and "Lineup Assistant" are taken: see [the name](#name-and-subtitle). `forbidden_words.txt` keeps third-party marks out of the texts |
| 2.5.1 Public APIs | No private API | None in Release: the one `dlsym` (Mac snapshots) compiles in Debug only; no `NSSelectorFromString`, `NSClassFromString` or private framework |
| 2.5.4 Background modes | Each declared mode used for its purpose | `location` was declared without being used (significant changes and region monitoring need no background mode): removed. `audio` plays a guided workout's spoken cues with the screen locked; `fetch` and `remote-notification` refresh the lists and widgets |
| 2.5.6 Web browsing | WebKit for any in-app browser | No web view: links open in Safari. The server's remote browser is never shown in the app |
| 4.2 Minimum functionality | More than a website, useful on its own | Native iPhone and Mac app (widgets, Live Activities, controls, Shortcuts, menu bar, offline copy). It needs the user's server, and the demo shows everything without one |
| 4.5.4 Push notifications | Not required for the app to work | The app works fully without them; they are asked for on the last onboarding step, optional |
| 5.1.1(i) Privacy policy | A link in App Store Connect **and inside the app** | Was missing in the app: Settings › About now links the privacy policy and the support page (`LINEUP_SITE_HOST`) |
| 5.1.1(ii), (iii) Permissions | Purpose strings, only what the feature needs | Every purpose string is present and says where the data goes (camera, photos, microphone, Face ID, location when in use and always, AlarmKit, local network) |
| 5.1.1(v) Account deletion | Deletion in the app when it creates accounts | No account is created. Unpairing deletes the device's token and data |
| 5.1.2(i) Third-party AI | Disclose where personal data goes, including to a third-party AI, and get permission | The app sends nothing to an AI provider: the user's own hub calls the model provider the user chose, with their own account. Settings › About says so, as do the privacy policy and the review notes. Residual risk: a reviewer may still ask for an in-app consent; the answer is that the user configured that provider on their own server |
| 1.2 User-generated content | Filtering and reporting for content shared between users | Nothing is shared between users: each person sees only their own hub's data |
| 5.2.1 Third-party marks | No marks without permission | None in the store texts (`forbidden_words.txt`). In the app, GitHub and Azure DevOps name the sources of the Work lists, and "Claude" the coding agent the user's own computers run (five strings, such as "Confier à Claude…"): they say what the user connected, not who made the app. A reviewer could still ask; then word them generically |
| Export compliance | Encryption declared | `ITSAppUsesNonExemptEncryption` is `NO`: only Apple's HTTPS stack, the Keychain and a SHA-256 hash, all exempt. No question per build |
| Personal data in the build | Nothing personal in a public build | None in the code, the fixtures or the strings (names like Jo and Sam, `example.com` hosts). The assistant's name comes from the hub (`GET /about`, "Assistant" by default); only `LINEUP_ASSISTANT_NAME` could add one, see above |
| Debug tools | No test menus in the store build | The component gallery opens in Debug builds only; the screenshot hooks (`-HubMock`, `-HubRoute`…) answer only to launch arguments |

Found and left as they are, not review blockers:

- The `NSExceptionDomains` entries in both `Info.plist` files are IP ranges (`10.0.0.0/8`…),
  which App Transport Security does not read; it does not apply to IP addresses at all, so
  plain HTTP to a home address works anyway, and `HubClient` is what limits it to home
  network ranges. A hub named `something.local` would need `NSAllowsLocalNetworking`.
- The iPhone app is iPhone only (`TARGETED_DEVICE_FAMILY` 1), so no iPad screenshots are
  needed; App Review may still open it on an iPad, where it runs in iPhone mode.

## Store texts

French is the app's primary language (`developmentLanguage: fr`). Paste each block into App
Store Connect › the app › the version (description, keywords, promotional text, what's new,
URLs) and › App Information (name, subtitle). Spanish and Chinese are drafts for later: add
those localizations only once the app's interface speaks them.

### Name and subtitle

The plain "Lineup" is taken on the App Store, and so is "Lineup Assistant" (checked on
2026-12-08). The home-screen name stays "Lineup" (`CFBundleDisplayName`). A store name is
unique across the whole store: if one is refused, take the next line of
`metadata/<locale>/name_options.txt`, with its subtitle.

| Locale | First choice | Then |
|---|---|---|
| French | Lineup – Assistant personnel | Lineup – Ton propre assistant · Lineup – Agent auto-hébergé · Lineup - Home Agent |
| English | Lineup: Your Own Assistant | Lineup – Personal Assistant · Lineup – Self-Hosted Agent · Lineup - Home Agent |
| Spanish | Lineup – Asistente personal | |
| Chinese | Lineup – 私人助理 | |

<!-- metadata: fr-FR/name.txt -->
```text
Lineup – Assistant personnel
```

<!-- metadata: fr-FR/subtitle.txt -->
```text
Ta journée, depuis ton serveur
```

<!-- metadata: en-US/name.txt -->
```text
Lineup: Your Own Assistant
```

<!-- metadata: en-US/subtitle.txt -->
```text
Runs on a server you control
```

### French

<!-- metadata: fr-FR/promotional_text.txt -->
```text
Tout ce qui t’attend au même endroit : revues, rappels, séances et repas, depuis l’assistant que tu héberges toi-même. Pas encore de serveur ? Essaie la démo.
```

<!-- metadata: fr-FR/description.txt -->
```text
Lineup est l’app de ton assistant personnel, qui tourne sur ton propre serveur : ton hub. L’assistant garde un œil sur ton travail et ta journée ; Lineup te montre ce qui t’attend, sur iPhone et sur Mac, et te laisse agir en un geste.

TON SERVEUR, TES RÈGLES
Lineup ne parle qu’au hub avec lequel tu l’appaires. Pas de compte chez nous, pas de mesure d’audience, pas de publicité, aucun suivi. Les règles de sécurité de l’assistant, ce qu’il peut faire seul et ce qui attend toujours ton accord, sont appliquées par le code du serveur, pas laissées à un prompt. Lineup te montre ses demandes et te laisse les accorder ou les retirer.

CE QU’ELLE MONTRE
• Aujourd’hui : ce qui t’attend, pro et perso, en une phrase et une liste.
• Pro : les pull requests et les vérifications de CI qui attendent une revue ou une correction, tes rappels, les tâches confiées à un de tes ordinateurs et les sessions de tes agents de code.
• Perso : des programmes d’entraînement avec un déroulé guidé, des annonces vocales et une activité en direct ; des recettes pas à pas ; un journal des repas à partir d’une photo ou d’une phrase ; des minuteurs de cuisine qui sonnent même en silencieux.
• Savoir : les notes que ton assistant garde, avec la recherche et les liens entre elles.
• Lieux : les lieux que ton assistant surveille, et ce qu’il fait quand tu arrives ou repars. Facultatif, désactivé par défaut.
• La discussion avec ton assistant, à l’écrit ou à la voix.
Ton hub décide de ce que Lineup montre : une fonctionnalité coupée là-bas quitte l’app sur tous tes appareils, et revient avec ses données quand tu la rallumes.

FAITE POUR TON IPHONE ET TON MAC
Widgets, commandes du centre de contrôle, activités en direct, Raccourcis, Spotlight, et sur le Mac un menu dans la barre des menus, des raccourcis clavier et une palette de commandes. Tout reste lisible hors ligne, et ce que tu changes hors ligne part dès que la connexion revient. Face ID ou Touch ID peut verrouiller l’espace Pro.

POUR COMMENCER
Lineup a besoin d’un hub : le serveur open source avec lequel elle s’appaire, que tu installes toi-même en quelques étapes. Tape l’adresse de ton hub, puis appaire l’app avec le code qu’il te donne, un QR code ou un lien.
Pas encore de serveur ? Touche « Essayer la démo » sur le premier écran pour découvrir toute l’app sur des données d’exemple. Rien n’est envoyé nulle part, et tu quittes la démo depuis Réglages.

LANGUES
Français et anglais.
```

<!-- metadata: fr-FR/keywords.txt -->
```text
auto-hébergé,agent,ia,rappels,pull request,revue de code,séance,recettes,repas,widgets,vie privée
```

<!-- metadata: fr-FR/release_notes.txt -->
```text
Première version sur l’App Store. Pas encore de serveur ? Touche « Essayer la démo » sur le premier écran.
```

Support URL `https://lineup-agent.tech/fr/docs/support/`, privacy policy URL
`https://lineup-agent.tech/fr/docs/privacy/`.

### English

<!-- metadata: en-US/promotional_text.txt -->
```text
Everything that waits for you, in one place: reviews, reminders, workouts and meals, from the assistant you host yourself. No server yet? Try the demo.
```

<!-- metadata: en-US/description.txt -->
```text
Lineup is the app of your personal assistant, which runs on your own server: your hub. The assistant keeps an eye on your work and your day; Lineup shows you what needs you, on iPhone and Mac, and lets you act on it in a tap.

YOUR SERVER, YOUR RULES
Lineup talks only to the hub you pair it with. No account with us, no analytics, no ads, no tracking. The assistant's safety rules, what it may do on its own and what always waits for your approval, are enforced in the server's code rather than left to a prompt. Lineup shows its requests and lets you grant or revoke them.

WHAT IT SHOWS
• Today: what waits for you across work and personal life, in one sentence and one list.
• Work: the pull requests and CI checks that need a review or a fix, your reminders, the tasks you handed off to one of your computers, and the sessions your coding agents ran.
• Personal: workout programmes with a guided runner, voice cues and a Live Activity; recipes step by step; a meal journal from a photo or a sentence; kitchen timers that ring even in silent mode.
• Knowledge: the notes your assistant keeps, searchable and linked to each other.
• Places: the places your assistant watches, and what it does when you arrive or leave. Optional and off by default.
• A chat with your assistant, typed or spoken.
Your hub decides what Lineup shows: a feature you turn off there leaves the app on every device, and comes back with its data when you turn it on again.

MADE FOR YOUR IPHONE AND YOUR MAC
Widgets, Control Center controls, Live Activities, Shortcuts, Spotlight, and on the Mac a menu bar extra, keyboard shortcuts and a command palette. Everything stays readable offline, and what you change offline is sent when you are back online. Face ID or Touch ID can lock the work space.

GETTING STARTED
Lineup needs a hub: the open-source server it pairs with, which you install yourself in a few steps. Type your hub's address, then pair with the code it gives you, a QR code or a link.
No server yet? Tap "Try the demo" on the first screen to explore the whole app on sample data. Nothing is sent anywhere, and you leave the demo from Settings.

LANGUAGES
English and French.
```

<!-- metadata: en-US/keywords.txt -->
```text
self-hosted,agent,ai,reminders,pull request,code review,workout,recipes,meal log,widgets,privacy
```

<!-- metadata: en-US/release_notes.txt -->
```text
First release on the App Store. No server yet? Tap "Try the demo" on the first screen.
```

Support URL `https://lineup-agent.tech/docs/support/`, privacy policy URL
`https://lineup-agent.tech/docs/privacy/`.

### Spanish and Chinese drafts

The same fields are in [metadata/es-ES](../apple/AppStore/metadata/es-ES) and
[metadata/zh-Hans](../apple/AppStore/metadata/zh-Hans), within Apple's limits. The site has
no Spanish or Chinese pages: their URLs are the English ones. Check the demo button's
label ("Probar la demo", "试用演示") against the app's own translation before using them.

### Review notes

App Store Connect › the version › App Review Information › Notes. Sign-in required: **no**.
Contact: a person who answers within a day.

<!-- metadata: review_information/notes.txt -->
```text
Lineup is the app of a personal assistant the user hosts on their own server, called their "hub" (open-source software: github.com/robinalexandre/lineup). There is no account and no backend of ours: the app talks only to the hub the user pairs it with. A reviewer has no hub, so the app has a built-in demo on fictional sample data that shows every screen and feature. In the demo nothing is sent over the network.

HOW TO REVIEW (iPhone)
1. Launch the app. The first screen is "Welcome" ("Bienvenue" in French).
2. Tap "Try the demo" ("Essayer la démo"), the text button under "Pair this device".
3. The app opens on sample data. A banner at the top of the lists says it is a demo and that nothing is sent.
4. Every tab can be explored: Today, Work (Pro), Personal (Perso), the assistant's chat, Places, Search. Settings is the gear button at the top of Today.
5. Settings > About has the privacy policy and support links, and "Leave the demo", which returns to the first screen. The banner has the same button.
The interface follows the device language: English or French.

ON THE MAC
The same "Try the demo" button is in the welcome window. Leave the demo from the banner, or Lineup > Settings (Cmd-,) > About.

A LIVE SERVER, IF YOU PREFER
If you would rather pair with a real hub, reply in App Store Connect and we will send the address of a test hub and a pairing code valid during your review.

THE ASSISTANT AND AI
The assistant's answers are written by the AI model the user chose on their own server, with their own provider account or a model running on their own machine. The app only shows them. The publisher runs no AI service and receives no content; Settings > About and the privacy policy say so. In the demo the assistant's answers are canned sample text.

PERMISSIONS
All optional, asked when the feature is first used:
- Notifications and alarms: the onboarding's last step (not shown in the demo). Alarms ring kitchen and workout timers.
- Camera: photographing a meal, scanning the pairing QR code.
- Photo library: attaching a photo to a meal.
- Microphone: a voice message to the assistant.
- Face ID: optional lock of the work space and of the position history.
- Location: off by default, turned on by the user in Settings > Devices > Location. It uses region monitoring and significant location changes for the user's own places, never continuous tracking, and sends them only to the user's own hub.
- Local network: reaching a hub that runs at home.

BACKGROUND MODES
- audio: the spoken cues of a guided workout keep playing while the screen is locked (Personal > a workout programme > start the guided session, then lock the phone).
- fetch and remote-notification: refresh the lists and widgets when the hub reports a change.
Notifications are optional: the app works fully without them.

ENCRYPTION
Only Apple's HTTPS stack, Keychain and a SHA-256 hash (exempt). ITSAppUsesNonExemptEncryption is NO.
```

## Questionnaires

### Category and copyright

- Primary category **Productivity**, secondary **Utilities**.
- Copyright: `2026 The Lineup contributors` (change it to the publisher's name if you
  prefer; it is shown on the store page).
- Content rights: the app shows only the user's own data, no third-party content.
- Price: free, no in-app purchase.

### Age rating

App Store Connect › App Information › Age Rating. Expected result: **9+**, because of the
health and wellness content.

| Question | Answer | Why |
|---|---|---|
| Parental controls | No | |
| Age assurance | No | |
| Unrestricted web access | No | No in-app browser; links open in Safari |
| User-generated content | No | Nothing is shared between users |
| Social media | No | |
| Messaging and chat | No | The chat is with the user's own assistant, never with other people |
| Shared location | No | The position goes to the user's own server only, never to another person |
| Advertising | No | |
| Mature themes (profanity, horror, alcohol, dating) | None | |
| Medical or treatment information | None | |
| Health or wellness topics | **Yes** | Calorie and protein estimates, meal advice, workout programmes |
| Sexuality, nudity, violence, weapons | None | |
| Gambling, simulated gambling, contests, loot boxes | None | |

### App Privacy

App Store Connect › App Privacy. Privacy policy URL:
`https://lineup-agent.tech/docs/privacy/`.

- **Do you or your third-party partners collect data from this app?** **No** ("Data Not
  Collected").
- Why: Apple counts as collected what leaves the device so that the publisher or its
  partners can read it beyond serving the request. Everything Lineup sends goes to the
  user's own server, which the publisher cannot reach; the app has no analytics, no
  advertising, no crash SDK and no third-party SDK (its one package, Apple's
  swift-markdown, runs on the device); no push relay runs
  ([before you submit](#before-you-submit)). Crash reports come from Apple's own opt-in
  sharing, which is not declared.
- **Tracking**: no. `NSPrivacyTracking` is false and there is no tracking domain.

## Screenshots

Taken from the demo data with `sh apple/AppStore/screenshots.sh` (light, 9:41, full
battery), and kept on the branch
[chore/proof/app-store-screenshots](https://github.com/robinalexandre/lineup/tree/chore/proof/app-store-screenshots).

| Platform | Size | Needed | Files |
|---|---|---|---|
| iPhone 6.9" | 1320 × 2868 portrait | Yes, 1 to 10; smaller iPhones reuse them | `iphone-6.9/<language>/01-today.png` … `07-places.png` (7) |
| iPad | | No: the app is iPhone only | |
| Mac | 2560 × 1600 | Yes, for the Mac platform | `mac/<language>/01-today.png` … `05-knowledge.png` (5) |

The order on the store page: Today, a pull request, Work, Personal, meals, knowledge,
places; on the Mac: Today, a pull request, sport, meals, knowledge. French is there today;
English pictures come from the same script once the app speaks English
(`LINEUP_SHOT_LANGUAGE=en`).

## In App Store Connect, step by step

1. **Create the app record** (Apps › + › New App), unless it exists: platforms iOS (add
   macOS later), name from [the name](#name-and-subtitle), primary language French, the
   store build's bundle id (`LINEUP_BUNDLE_ID`), an SKU of your choice (`lineup-ios`).
2. **Get a build**: run the App Store workflow in Xcode Cloud (distribution "TestFlight
   and App Store"). The build shows in TestFlight after processing; install it from
   TestFlight once, tap "Try the demo", and check Settings › About opens both pages.
3. **App Information**: name and subtitle per localization (add English with the "+" next
   to the language), category, content rights, age rating (above).
4. **Pricing and Availability**: free; every country, or France and the EU first.
5. **App Privacy**: privacy policy URL, then "Data Not Collected" (above).
6. **The version (1.0)**: for French and English, the promotional text, description,
   keywords, support URL, what's new; the screenshots of the 6.9" iPhone; then **Build** ›
   pick the Xcode Cloud build; App Review Information: no sign-in, contact, the notes.
7. **Release**: "Manually release this version", the first time.
8. **Add for Review**, then **Submit**. The first review usually takes from a day to a few
   days; a question comes back in App Store Connect's messages (Resolution Center).
9. **The Mac, when ready**: on the same record, "+" next to the platforms › macOS. It
   shares the bundle id (one purchase for both); it needs its own build (the workflow's
   `Lineup-macOS` archive), its Mac screenshots, and its own submission.
10. **Updates**: raise `MARKETING_VERSION` in `apple/Config/Base.xcconfig`, run the
    workflow, create the new version in App Store Connect, write `release_notes.txt`,
    submit.

## What usually gets such an app rejected

| Reason | How it was pre-empted |
|---|---|
| 2.1: the reviewer cannot get past the first screen without a server or an account | "Try the demo" on the first screen, the whole app on sample data; the notes say where it is and offer a live test hub |
| 2.1: the reviewer cannot find a feature the notes or the description name | The notes walk through each tab and where Settings, the demo's exit and the policy are |
| 2.5.4: a background mode the reviewer cannot see in use | `location` removed; the notes say how to hear `audio` working |
| 5.1.1(i): no privacy policy inside the app | Settings › About links it |
| 5.1.2(i): data sent to a third-party AI without disclosure | The app sends nothing to an AI; About, the policy and the notes say the user's server calls the provider the user chose |
| 4.2: "the app needs an external service and does little on its own" | The description says it is the app of a self-hosted server, and the demo shows a full native app |
| 2.3: metadata that does not match the app, or placeholder text | Texts written from the demo's screens; `check_metadata.py --release` refuses a placeholder or a forbidden word |
| 5.1.1: permission asked at launch with no reason | Each permission is asked when its feature is first used, with a purpose string that says where the data goes |
