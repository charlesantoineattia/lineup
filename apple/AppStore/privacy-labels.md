# App Privacy answers

What to answer in App Store Connect > App Privacy for Lineup, and why. Apple asks what
*the developer or its partners* collect: data sent off the device in a way that lets them
read it for longer than it takes to serve the request. The privacy manifests
(`App/Shared/Resources/PrivacyInfo.xcprivacy`, and one per extension) say the same thing.

**Today no push relay runs for the published app, so the answer is "Data Not Collected"**
(docs/app-store.md, "App Privacy"; `PrivacyInfo.xcprivacy` declares no collected type). The
relay rows below are what changes the day a publisher runs one for hubs without their own
APNs key (`HUB_PUSH=relay`, docs/hub.md "Push notifications"): then the answer becomes
"Recommended answers with a relay", and docs/privacy.md and the manifests change with it.

## Where the data goes

| Data | Goes to | Who can read it |
|---|---|---|
| Everything the app shows and writes (PRs, reminders, notes, workouts, meals and their photos, places, positions, sessions) | The user's own hub, the server they host and pair with | The user. The publisher has no access to any hub |
| The pairing token | The device's Keychain and the user's hub | The user |
| The APNs device token, the notification categories and the device's name | The user's hub (`PUT /devices/me/push`) | The user |
| A notification: a generic alert, a badge, a category and an opaque `ref` | Only when the user's hub has no Apple push key of its own: the hub sends it to the publisher's push relay (`hub_relay.py`), which forwards it to Apple. The app fetches the real text from the hub (`GET /notifications/{n}`) | Nobody: the relay keeps nothing about a push |
| The SHA-256 of the APNs device token | The push relay's database, with the id of the hub that registered it and the date | The publisher, as an opaque hash |
| Demo mode | Nowhere: sample data bundled in the app | Nobody |

The app has no analytics, no advertising, no crash SDK, no third-party SDK that collects
anything (its one package, swift-markdown, is Apple's and runs on the device). Crash reports
come from Apple's own opt-in sharing, which the developer does not declare.

### What the push relay keeps

Fill this from the relay you run, and keep docs/privacy.md in step:

- **Per hub**: an id, the name the hub chose, a hash of its secret, when it registered, the
  day of its last push; when an idle hub is deleted.
- **Per device**: the SHA-256 of the APNs device token, the hub that registered it, when;
  when the binding lapses. The token itself should travel in request bodies only (never in a
  URL an access log would keep) and not be stored.
- **Per push**: nothing beyond the request.
- **Logs**: what they hold. The address a relay sees is the hub's server, never the user's
  iPhone or Mac: the app never talks to the relay.

## Recommended answers with a relay

**Do you or your third-party partners collect data from this app?** Yes, one type:

| Data type | Collected | Linked to the user's identity | Used for tracking | Purposes |
|---|---|---|---|---|
| Identifiers > Device ID | Yes (the hash of the APNs token, on the push relay) | No | No | App Functionality |

Every other type: **not collected**. In particular Location, Photos, Health and Fitness,
User Content, Contacts, Browsing and Search History, Usage Data and Diagnostics are not
collected: they go to the user's own server only, which the publisher cannot reach.

Why declare the device ID at all: the relay keeps a hash of the token longer than serving
one request. A hash of a push token is pseudonymous, not anonymous, so it is declared. It is
not linked to an identity: there is no account, and the hub's name is free text chosen by
whoever hosts it.

**Without a relay**, or with one that keeps no hash beyond a request: "Data Not Collected",
the answer today. Change the App Store answer and `NSPrivacyCollectedDataTypes` in
`App/Shared/Resources/PrivacyInfo.xcprivacy` together.

## Required-reason APIs (privacy manifests)

| Category | Reason | Where | Targets |
|---|---|---|---|
| UserDefaults | `CA92.1`: the app's own defaults (device settings, the Pro lock, the demo choice) | `App/Shared/Stores/SettingsStore.swift`, `Packages/HubKit/Sources/HubStore/DemoMode.swift`, features' screenshot hooks | App |
| UserDefaults | `1C8F.1`: the App Group shared with the widgets and the notification extension | `HubIntents` (`IntentRuntime`, `HubLinks`, `SpaceFocusFilter`, `WidgetLoader`) | App, widgets, notification service |
| File timestamp | `C617.1`: modification dates of the app's own cache files, in its container and App Group | `Packages/HubKit/Sources/HubStore/StorageLocation.swift` | App, widgets, notification service |

Not used: system boot time, disk space, active keyboards. Search `App/`, `Extensions/` and
`Packages/HubKit/Sources/` again when a feature reads file dates, free space or uptime.
