# Hub API

The contract between the **Lineup** app (iPhone and Mac) and this agent: what the app may
rely on. The operator's guide is [hub.md](hub.md). The API, its settings and its modules
are named "hub" (`/hub/v1`, `HUB_*`, `hub*.py`, the `hub://` links).

The sections keep the numbers of the app's full contract, so a section this server does
not serve yet is missing here rather than renumbered. Served today: §1 (basics), §2
(devices and pairing), §3 (the `space` field and `/settings`), §4 (freshness, for the
notes repository), §10 (the copy of the notes repository) and §11 (push notifications).
A route of the full contract that is not listed in §13 answers `404 not_found`, which the
app reads as "not set up on this server".

## 1. Basics

- **Base URL**: `<PUBLIC_URL>/hub/v1`. Every route answers `404` while `HUB_ENABLED` is
  off.
- **Format**: JSON, UTF-8, `Content-Type: application/json`. Request bodies may be sent
  with `Content-Encoding: gzip`.
- **Times**: instants are ISO 8601 UTC with a `Z` (`2026-11-26T14:32:05Z`). Local days
  are `YYYY-MM-DD`, local times `HH:MM`. A time zone is an IANA name (`Europe/Paris`).
- **Headers on every response**: `Cache-Control: no-store`, `Referrer-Policy:
  no-referrer`, `X-Robots-Tag: noindex, nofollow, noarchive`, `X-Frame-Options: DENY`,
  `X-Content-Type-Options: nosniff` and a `Content-Security-Policy` that allows nothing.
- **Language**: `detail` messages are English, for developers. The app maps `code` to
  its own words.
- **Text fields** (names, titles): whitespace is folded to single spaces and control or
  format characters (NUL, bidi overrides, zero-width spaces) are dropped; the zero-width
  joiner is kept, and tag characters only inside a subdivision flag.
- A body holding `NaN`, `Infinity`, a number out of a double's range or a lone surrogate
  escape (`"\ud800"`) is malformed JSON (`400`).
- The routes are not listed in the OpenAPI schema.

### 1.1 Errors

Every error is `{"detail": string, "code": string, "field"?: string}`.

| Status | `code` | When |
|---|---|---|
| 400 | `bad_request` | Malformed JSON, unknown query value |
| 401 | `unauthorized` | Missing, unknown or revoked token |
| 403 | `forbidden` | The token's kind may not call this route (§2.1) |
| 404 | `not_found` | Unknown route or id, or the feature is not configured |
| 412 | `changed_elsewhere` | `If-Match` does not match. The body also carries `current` (the item as it is now) |
| 413 | `too_large` | Body over the route's limit |
| 422 | `invalid` | Validation. `field` names the field when there is one |
| 429 | `rate_limited` | Pairing attempts, with `Retry-After` |
| 500 | `internal` | An error the server did not plan for (logged on the server) |
| 502 | `upstream` | GitHub or another service did not answer |
| 503 | `disabled` | A feature that needs a setting which is not set (push notifications) |

### 1.2 Conditional requests

- Every `GET` that returns JSON carries a weak `ETag` (a hash of the body). The client
  keeps it with its cached copy and sends `If-None-Match`; an unchanged resource answers
  `304` with no body.
- An item stored in the notes repository carries `rev`: the git blob sha of its file. A
  write on it sends `If-Match: "<rev>"`; a mismatch answers `412` with `current`.

### 1.3 Idempotent creation

A `POST` that creates something accepts `Idempotency-Key: <uuid>`. The server keeps the
key and its response for 24 hours and replays the response on a repeat.

- Keys are scoped to the calling device and are 1 to 100 letters, digits or `. _ : -`
  (else `400`). A replay carries `Idempotent-Replayed: true`.
- Only successful answers are kept: a retry after a `4xx` runs again.
- A repeat sent while the first request still runs waits for it, then gets its answer.
- A key already used on another route or method, or with another body, answers `422
  invalid` with `field: "Idempotency-Key"`.
- `POST /pairing-codes` ignores the header: a replay would need the code kept in clear,
  and minting twice is harmless.

### 1.5 Limits

Request bodies are at most 32 KiB, as sent and once inflated.

## 2. Authentication

### 2.1 Tokens

One bearer token per device: `Authorization: Bearer hub_<43 url-safe characters>`.

- The server stores only `sha256(token)` (in `HUB_DIR/hub.sqlite`, readable by the
  agent's user only) and compares in constant time. The token is shown once, in the
  pairing response.
- A token has a **kind**: `app` (the Lineup app, every route) or `uploader` (a computer's
  hook that uploads coding sessions; only `GET /devices/me` today).
- `AGENT_API_TOKEN` is accepted on `POST /pairing-codes` only.
- Each authenticated request updates `last_seen_at` (at most once a minute).

### 2.2 Pairing

| Method + path | Auth | Request | Response |
|---|---|---|---|
| `POST /pairing-codes` | `AGENT_API_TOKEN` bearer, or an `app` device | `{"kind": "app" \| "uploader", "name"?: string}` | `201 {"code": string, "expires_at": instant, "pair_url": "hub://pair?host=<host>&code=<code>"}` |
| `POST /devices/pair` | none (rate limited: 5 codes tried per minute per address; each live code locked after 100 000 wrong codes from anyone) | `{"code": string, "name"?: string (1-60), "platform": "ios" \| "macos" \| "windows" \| "linux", "machine"?: string \| null, "app_version"?: string}` | `201 {"device": Device, "token": string}` |

- A code is 10 characters from an unambiguous alphabet, valid 10 minutes, usable once.
  Only its hash is stored. A wrong, used or expired code answers `404`. It may be typed
  in lower case, with spaces or dashes.
- The address the limit counts is the caller's, from `X-Forwarded-For` when the reverse
  proxy is trusted (`FORWARDED_ALLOW_IPS`, [hub.md](hub.md)); an IPv6 caller is counted by
  its /64. Every code tried spends its address's budget; a `422`, or a `429` from that
  budget, spends nothing.
- Each wrong code counts one failure against every live code, since it cannot say which
  one it aimed at; a code with 100 000 failures is locked (`404`, as a wrong one).
- Without a `name`, the device takes the one given with the code, else its platform's
  ("iPhone", "Mac", "Windows PC", "Linux").
- The first device is paired with a code minted with `AGENT_API_TOKEN`, or by the agent's
  tool `send_hub_pairing_link`, whose `hub://pair` link the code writes under the reply,
  out of the model's sight ([hub.md](hub.md#pairing-the-first-device)). Later devices are
  paired from an already paired one.
- `machine` is the computer's sync name (`mac`, `work-laptop`). It is `null` on an
  iPhone, which counts as `iphone` wherever a note names the machine it is from or for.

### 2.3 Devices

| Method + path | Request | Response |
|---|---|---|
| `GET /devices` | | `{"devices": [Device]}`: live devices, last seen first, then those unpaired in the last 30 days |
| `GET /devices/me` | | `{"device": Device}` |
| `PATCH /devices/me` | `{"name"?, "machine"?, "app_version"?}` | `{"device": Device}` |
| `DELETE /devices/{id}?cascade=true` | | `204`. Sets `revoked_at`; the token stops working at once, and so do the pairing codes the device minted that are not used yet. With `cascade=true`, the devices it paired (`paired_by`) are revoked too, and the ones those paired. Deleting oneself unpairs |

```json
Device = {
  "id": "d_3f9a1c2b",
  "name": "Sam's iPhone",
  "kind": "app",
  "platform": "ios",
  "machine": null,
  "app_version": "1.0 (12)",
  "created_at": "2026-11-26T09:00:00Z",
  "last_seen_at": "2026-11-26T14:32:00Z",
  "revoked_at": null,
  "paired_by": "agent",
  "push": {"registered": true, "environment": "production"},
  "is_me": true
}
```

`paired_by` is the id of the device that minted the code this one paired with, or
`agent` (a code from `AGENT_API_TOKEN` or the pairing tool).

### 2.4 About the hub

`GET /about`, with or without a token (the app calls it before pairing):

```json
{"assistant_name": "Nova", "languages": ["en", "fr"], "features": ["devices", "push", "settings"]}
```

- `languages`: the server's `LANGUAGE` first, then the others it speaks.
- `features`: the resources this hub serves, so the app offers only those screens. A
  route of a feature not listed answers `404 not_found`.
- `relay_hub`: with `HUB_PUSH=relay`, once the hub is registered with the relay, its id
  there (`h_…`, §11.4). Not a secret: the relay adds it to every push it carries, and the
  app shows only the pushes of its own hub. Absent otherwise.
- Nothing else: no device, no setting, nothing about the user but the assistant's name.

## 3. The `space` field

Every item carries `"space": "pro" | "perso"`, decided by the user's rule set. By default
only the reminders of the group `work` are Pro: **everything else is Perso until the user
says otherwise**. First match wins:

1. A front-matter key `space: pro` or `space: perso` (reminders, handoffs, tasks).
2. A kind in `pro_kinds` (`reminder`, `handoff`, `task`, `note`, `pr`, `review`, `build`,
   `issue`, `session`, `guide`, `log`, `meal`, `followup`): `pro`.
3. A reminder whose `group` is one of `pro_groups` (case and spacing aside): `pro`.
4. Anything else: `perso`.

A note of the knowledge base (`note`) follows its own `space:` (passed in its node's
`extra`), then `pro_kinds`, then its topics and the words of its name against
`kb_pro_topics` and `kb_perso_topics`: more Pro matches, or a tie with at least one, is
`pro`; more Perso matches is `perso`; else `perso`.

| Method + path | Request | Response |
|---|---|---|
| `GET /settings` | | `{"pro_groups": ["work"], "pro_kinds": [], "kb_pro_topics": [], "kb_perso_topics": [], "timezone": "Europe/Paris"}` |
| `PUT /settings` | any of the four lists, and `timezone` sent back unchanged | the same object |

- `PUT` replaces the lists it sends and keeps the others. Until the app writes one, each
  list is its setting (`HUB_PRO_GROUPS`, `HUB_PRO_KINDS`, `HUB_KB_PRO_TOPICS`,
  `HUB_KB_PERSO_TOPICS`); once written it is kept in `HUB_DIR/settings.json`.
- A group is folded, kept once (first spelling), at most 80 characters, at most 50
  groups. A kind must be one of the list above. A topic is lower-cased, at most 60
  characters, at most 100 per list. Anything else is `422` with the list's name in
  `field`. `timezone` is the server's `TIMEZONE`: any other value is `422`.
- List routes that hold both spaces accept `?space=pro|perso|all` (default `all`).

## 4. Freshness

Routes that show data read elsewhere carry a `sources` object. Today one source:

```json
"sources": {
  "notes": {"refreshed_at": "2026-11-26T14:31:40Z", "refreshed_by": "poll", "stale": false, "commit": "9f2c1ab", "errors": []}
}
```

- `notes` is the server's copy of `NOTES_REPO` (§10): when it last read it and why
  (`startup`, `poll`, `write`, `manual`), the commit it last read (7 characters), and
  `errors`: what the reads could not do, at most 5 English lines, `[]` once a read works
  again. `stale` is true over 2 hours since the last whole listing.
- `POST /refresh` (an `app` token) with `{"sources": ["notes"]}` answers `202
  {"refreshing": ["notes"], "skipped": {}, "pending": [], "sources": {"notes": …}}`.
  Without a body it asks for every source of the full contract (`notes`, `github`,
  `ado`, `sessions`, `kb`); one this server does not refresh is in `skipped` as
  `"not_configured"`. An unknown name answers `422` with `field: "sources"`. The answer
  waits up to 5 seconds for the read; one still running is in `pending`. A pull to
  refresh within 10 seconds of a good read is answered from the copy.

## 10. The copy of the notes repository

With `NOTES_REPO` and `GITHUB_TOKEN`, the hub keeps a copy of the repository's reminders
and handoffs folders (`ASSISTANT_REMINDERS_PATH`, `HANDOFFS_PATH`), of the agent's own
tasks folder with `TASKS_STORE=github`, and of the tasks folders `agents.json` names (the
handoff skill's list of assistants), in memory and in `HUB_DIR/cache.json` (mode 600: it
holds the decrypted copy of folders encrypted with git-crypt). It reads the whole
repository at startup and every 10 minutes, fetching only the files whose blob sha
changed (two GitHub calls when nothing did), and applies the agent's own writes at once.
No app request reads GitHub.

## 11. Push notifications

Pushes need `HUB_PUSH=direct` (the operator's own APNs key, for a Lineup they build and
sign) or `HUB_PUSH=relay` (the published app, through its publisher's relay); with
`off`, or a key that does not load, the routes below answer `503 disabled` and nothing is
sent.

### 11.1 Registration

| Method + path | Request | Response |
|---|---|---|
| `PUT /devices/me/push` | Below | `{"device": Device, "relay_hub"?: "h_…"}` |
| `DELETE /devices/me/push` | | `204` |

```json
{
  "apns_token": "hex",
  "environment": "sandbox" | "production",
  "bundle_id": "com.example.lineup",
  "locale": "en-US",
  "categories": {"handoff_new": true, "handoff_needs_you": true, "handoff_done": true,
                 "reminder_due": true},
  "hide_titles": false,
  "hide_work_titles": true,
  "badge": "all" | "pro" | "none"
}
```

- `apns_token` (hex) and `environment` are required; every other field takes the default
  shown. An unknown category is ignored, a known one must be a boolean (`422`, `field:
  "categories"`). When the server names its app (`HUB_APNS_BUNDLE_ID`), another
  `bundle_id` is `422`.
- A token another device row still holds (the app reinstalled and paired again) moves to
  the device that registers it, so nothing is sent twice. Unpairing clears it. A token
  Apple reports as gone (`410`, `BadDeviceToken`, `Unregistered`,
  `DeviceTokenNotForTopic`) is cleared.
- With `HUB_PUSH=relay`, the hub registers the token with the relay (§11.4) and answers
  `relay_hub`, its id at the relay, as `GET /about` does (§2.4): the app keeps it with the
  pairing and drops a relayed push whose `relay_hub` is another hub's. `relay_hub` is
  absent while the relay has not answered the hub's registration. `DELETE` releases the
  token at the relay.

### 11.2 Payload

```json
{
  "aps": {
    "alert": {"title": "Handoff from mac", "body": "Finish the release notes"},
    "category": "handoff.new",
    "thread-id": "handoffs",
    "interruption-level": "active",
    "badge": 3,
    "sound": "default"
  },
  "hub": {"n": "n_7c1e…", "kind": "handoff.new", "id": "2026-11-26-release-notes", "space": "perso", "url": "hub://handoff/2026-11-26-release-notes"}
}
```

- `apns-collapse-id` is `<kind family>:<item id>`, so an update replaces the previous
  notification of that item (hashed past Apple's 64 bytes). The texts are in the server's
  `LANGUAGE`.
- **Without its text.** A relayed push (in the relay's own shape, §11.4), a push about a Pro item, and any push to a device
  with `hide_titles`, carries a generic alert ("Lineup", "Something new for you"),
  `thread-id` `hub`, a collapse id that hashes the item id, and `hub` holds only `n`. It
  sets `mutable-content` unless the device has `hide_titles`, or the item is Pro and the
  device has `hide_work_titles` (the default): the app's notification service extension
  then calls `GET /notifications/{n}` → `{"title", "subtitle", "body", "kind", "id",
  "space"}` and swaps the text in. A tap opens the item from that answer. Notification
  texts are kept 7 days.
- **Silent refresh**: `{"aps": {"content-available": 1}, "hub": {"changed": ["reminders",
  "handoffs", "tasks"], "cleared": ["n_…"]}}` with `apns-push-type: background`.
  `cleared` lists notifications to remove because the item was handled (done, closed,
  gone), at most 100. Changes within 5 seconds share one silent push.
- **Badge only**: `{"aps": {"badge": 3}}`, priority 5, collapse id `badge`, sent with a
  silent refresh to each device whose count moved. The count, in the device's `badge`
  scope: due reminders, run notes `needs-you` or `failed`, and open handoffs from another
  machine.

### 11.3 What triggers a push

| Event (from a change of the copy, or the server's minute check) | `kind` | Level |
|---|---|---|
| A new handoff not written by this device's machine | `handoff.new` | active |
| A run note turns `needs-you` or `failed` | `handoff.needs_you` | time-sensitive |
| A run note turns `done` | `handoff.done` | passive |
| A reminder becomes due (each of its `times`); checked every minute | `reminder.due` | time-sensitive when it has a time |

- The first read of the copy is a baseline, not news.
- A reminder with a bare date pushes at 09:00. The last minute checked is kept in
  `hub.sqlite`: after a restart, the minutes missed are caught up for at most 15
  minutes, and a reminder's moment is never sent twice.
- A push failure never fails the request or the read that caused it. A push not
  answered, throttled (`429`) or failed (`5xx`) is tried once more a second later. At
  shutdown the pushes still queued are sent, for 5 seconds at most.

### 11.4 The relay, client side

With `HUB_PUSH=relay` the hub talks to the relay at `HUB_PUSH_RELAY_URL`:

- `POST /relay/v1/hubs` with `{"name": "Home hub"}`, once: the relay answers `{"hub":
  {"id": "h_…", …}, "secret": "relay_…"}`, kept in `HUB_DIR/push-relay.json` (mode 600)
  and asked again only when the relay no longer knows the secret (`401`).
- `POST /relay/v1/devices` with `Authorization: Bearer <secret>` and `{"device_token"}`,
  when a device registers for pushes (§11.1), and again when a push to it is refused with
  `403` (the relay pushes only to the tokens a hub registered); `DELETE /relay/v1/devices`
  with the same body when it unregisters.
- `POST /relay/v1/push` with `Authorization: Bearer <secret>` and `{"device_token",
  "environment", "payload"}`. The relay answers `200 {"apns_id"}`, or an error with
  `{"code", "reason"?}` (`410` clears the token).

The relay takes a fixed payload: `aps` with only `alert` (`title`, `body`), `badge`,
`sound`, `category`, `mutable-content` or `content-available`, and `ref`, nothing else. So a
relayed alert is the generic one of §11.2 with its `category`, and `ref` is the
notification's id (`n_…`, what `hub.n` holds in a direct push):

```json
{
  "aps": {
    "alert": {"title": "Lineup", "body": "Something new for you"},
    "category": "reminder.due",
    "mutable-content": 1,
    "sound": "default"
  },
  "ref": "n_7c1e…"
}
```

A badge-only push goes as `{"aps": {"badge": 3, "content-available": 1}}`, and a silent
refresh as `{"aps": {"content-available": 1}}`, without `hub.changed` and `hub.cleared`: the
app refreshes every list. The relay adds `"relay_hub": "h_…"`, this hub's id; the app shows
a relayed push only when it is the id its hub gave (§2.4, §11.1), then fetches
`GET /notifications/{ref}` and swaps the text in, keeping the generic one when that fails.
The relay sees a device token, a generic alert, a kind of event, a badge count and an
opaque `ref`, never a title, a body or an item id.

## 13. Route index

| Method + path | Token | Section |
|---|---|---|
| `GET /about` | none, or any | §2.4 |
| `POST /pairing-codes` | `AGENT_API_TOKEN` or `app` | §2.2 |
| `POST /devices/pair` | none | §2.2 |
| `GET /devices` | `app` | §2.3 |
| `GET /devices/me` | `app`, `uploader` | §2.3 |
| `PATCH /devices/me` | `app` | §2.3 |
| `DELETE /devices/{id}` | `app` | §2.3 |
| `GET /settings`, `PUT /settings` | `app` | §3 |
| `POST /refresh` | `app` | §4 |
| `PUT /devices/me/push`, `DELETE /devices/me/push` | `app` | §11.1 |
| `GET /notifications/{n}` | `app` | §11.2 |
