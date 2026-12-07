# Hub API

The contract between the **Lineup** app (iPhone and Mac) and this agent: what the app may
rely on. The operator's guide is [hub.md](hub.md). The API, its settings and its modules
are named "hub" (`/hub/v1`, `HUB_*`, `hub*.py`, the `hub://` links).

The sections keep the numbers of the app's full contract, so a section this server does
not serve yet is missing here rather than renumbered. Served today: §1 (basics), §2
(devices, pairing and the optional features), §3 (the `space` field and `/settings`), §4 (freshness, for the
notes repository), §6 (reminders, handoffs and assistant tasks; signed runs with
`HUB_SIGNING`),
§9.1, §9.3 and §9.4 (guides, workout logs, timers and images, with `GUIDES_ENABLED`),
§9.2 and the meal photos of §9.4 (the food journal, with `MEALS_ENABLED`),
§9.5 (requests to the assistant), §10 (the copy of the notes repository), §11 (push
notifications), §14 (the knowledge base),
§16 (the home sentinel), §17 (standing approvals) and §18 (follow-ups).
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
| 404 | `not_found` | Unknown route or id, or the feature is not configured or turned off (§2.5) |
| 409 | `not_set_up` | A feature the app cannot turn on: `missing` says what to do on the server (§2.5) |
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
  route of a feature not listed answers `404 not_found`. `devices` and `settings` are
  always there; every other name is an optional feature (§2.5), listed while the server
  runs it and the user did not turn it off. Today: `push` with `HUB_PUSH` on,
  `reminders`, `handoffs` and `tasks` (§6) with a notes repository, `requests` (§9.5)
  with a chat, `jobs` (a handoff sent to a coding job, §6.2) with coding jobs on, `kb`
  and `knowledge` (§14, the native and the web app's names for it) with `KB_URL` and
  `KB_TOKEN`, `guides` (§9.1) with `GUIDES_ENABLED`, `meals` (§9.2) with
  `MEALS_ENABLED`, `location` (§15) with `LOCATION_ENABLED`, `handoff_signing` (signed
  run notes, §6.2) with `HUB_SIGNING` and a notes repository, `sessions` (§8) with
  `HUB_SESSIONS`, and `autonomy` (§17),
  `followups` (§18) and `sentinel` (§16) when the
  server runs them.
- The app reads it again when it comes to the foreground, after it switches a feature,
  and on a silent push whose `changed` holds `features` (§11.2).
- `relay_hub`: with `HUB_PUSH=relay`, once the hub is registered with the relay, its id
  there (`h_…`, §11.4), and only when the call carries an `app` token. Not a secret, but
  the app shows only the relayed pushes that carry it, so it keeps the id only from an
  answer to its own token over https. Absent otherwise.
- Nothing else: no device, no setting, nothing about the user but the assistant's name.

### 2.5 Optional features

The user may turn an optional feature off in the app (Settings > Features) and on again
later. Off, it leaves `GET /about`, its routes answer `404 not_found` and the app hides
every screen, tab, card, widget, shortcut and notification action of it; its data stays
where it is, so turning it on again brings everything back.

| Method + path | Request | Response |
|---|---|---|
| `GET /features` | | `{"features": [FeatureState]}`, in the order of the list below |
| `PUT /features/{name}` | `{"on": bool}` | `{"feature": FeatureState}` |

```json
FeatureState = {
  "name": "meals",
  "label": "Meals",
  "setting": "MEALS_ENABLED",
  "on": true,
  "default": true,
  "served": true,
  "switchable": true,
  "missing": null,
  "restart_needed": false
}
```

- `label` and `missing` are in the language of `?lang=` (`en`, `fr`), else the first of
  `Accept-Language` the server speaks, else its `LANGUAGE`.
- `on`: the user's choice, else the setting (`default`, what `.env` says). `served`: in
  `GET /about` now.
- `switchable`: the app may turn it on and off without a new secret. A feature whose
  setting is a plain on/off (`MEALS_ENABLED`, `GUIDES_ENABLED`, `STANDING_APPROVALS`,
  `FOLLOW_UPS`, `SENTINEL`, `HUB_SESSIONS`, `HUB_DEV`) is switchable when the rest of what it needs is set; one that
  needs a service or a secret (`NOTES_REPO`, `KB_URL`, a chat, coding jobs) is switchable
  once the server runs it, to hide it and show it again. Otherwise `missing` says what to
  do on the server, and `PUT` answers `409 not_set_up` with that sentence in `missing`.
  `push` is set on each device (§11.1) and `handoff_signing` (`HUB_SIGNING`) only in the
  server's `.env`: `PUT` answers `400`, and `features.json` does not change them.
- `restart_needed`: the change is kept, but part of it waits for the server's next
  start. Turned on, a feature the server did not start shows at once where it can (the
  guides and the meals start for the app; the assistant's own tools for them come with
  the next start), else at the next start. Turned off, it is hidden at once; standing
  approvals stop applying at once, and what the assistant does with the others (its
  tools, its watch) stops at the next start.
- The assistant's own features, with no screen in the app, are listed too, never in
  `GET /about`: `dreams`, `foresight` (`DREAMS_ENABLED`, `FORESIGHT_ENABLED`), `workouts`
  (Withings), `investments` (Trade Republic), `car`, `cameras`, `router`, `voice_replies`
  (ElevenLabs) and `browser`. For them `served` says whether the server runs it now, and
  every switch applies at its next start (`restart_needed`). One with a plain on/off is
  switchable when the rest is set; another is switchable once `.env` sets it up, and
  turning it off blanks its setting at startup (`CAR_PROVIDER`, `ELEVENLABS_API_KEY`...)
  until it is turned on again.
- The choices are kept in `HUB_DIR/features.json` (mode 600) and win over `.env` at
  startup too: `.env` stays the default for a feature the app never switched.
- `PUT` needs an `app` token; each change is logged with the device that made it, and
  sends the other devices a silent refresh with `changed: ["features"]`.

**Adding a feature.** Every optional feature the app checks for is one `Feature` in
`FEATURES` (`src/intelligent_home_agent/hub_features.py`), and its module adds its name
to `app.state.hub_features` once it runs:

```text
Feature(
    "meals",                                  # its name in GET /about
    "MEALS_ENABLED",                          # the setting that turns it on
    {"en": "Meals", "fr": "Repas"},           # its name for the user
    _wizard("Needs MEALS_ENABLED", "Il faut MEALS_ENABLED"),  # what to do on the server
    paths=("/meals", "/meal-photos"),         # its routes, 404 while it is off
    requires=None,                            # what else a boolean setting needs, if any
),
```

A feature of the assistant alone sets `runs=lambda s: ...` (whether it runs with these
settings) instead of `paths`, and, when its setting is not a plain on/off, `off={...}`
(the settings that turn it off at startup).

A name no `Feature` claims is still listed as it runs, but the user cannot turn it off:
register it. `tests/test_hub_features.py` checks that every route of a feature's module
belongs to it.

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
  `"not_configured"`, or as `"uploaded"` for `sessions` when they are on (each computer
  sends them, §8). An unknown name answers `422` with `field: "sources"`. The answer
  waits up to 5 seconds for the read; one still running is in `pending`. A pull to
  refresh within 10 seconds of a good read is answered from the copy.

## 6. Reminders, handoffs, assistant tasks

These live in `NOTES_REPO`: the reminders folder (`ASSISTANT_REMINDERS_PATH`, closed ones
in its `past/`), the handoffs folder (`HANDOFFS_PATH`, closed ones in its `done/`) and the
tasks folders (the server's own with `TASKS_STORE=github`, and those `agents.json` names,
each with its `past/`). The hub serves them from its copy (§10) and writes them through
the same `NotesRepo` the agent's tools use (`hub_notes.py`). The routes answer `404
not_found` without a notes repository.

- Every write on an item (edit, done, snooze, restore, cancel, reply, skip, space, delete)
  is made against the file as GitHub has it at that moment, never the copy, and accepts
  `If-Match`. The `current` of a `412` is built from GitHub's version, which the copy then
  takes. A write that loses a race on GitHub is made once more on the new version before
  it answers `412`. A note GitHub no longer has answers `404`.
- `POST /reminders`, `POST /handoffs` and `POST /handoffs/{id}/reply` accept
  `Idempotency-Key` (§1.3): a reply sent again with its key is not added twice.
- A field that holds a key or token shape (`ghp_…`, `github_pat_…`, `sk-ant-…`, `sk-proj-…`,
  `AKIA…`, `xoxb-…`, a private key header) is `422` on that field. A reply has them
  replaced by `[redacted]` instead. Every write checks the whole text it would commit: a
  note that already holds one (written on a computer) answers `422 invalid` to any change.
  `502 upstream` is kept for GitHub's own failures; the writer's refusals are `422` (a key
  or token, no front matter) or `409 name_taken`.
- A move (done, cancel, restore) that finds the note changed takes its copy back, so a
  note is never in both folders. The moved note keeps its file name, with `-2`… when the
  target folder has one of that name already: the item answered carries the new `id`.
- Moves and deletes are safe to send again: a move whose note is no longer in its folder,
  while the folder it goes to has the note of that id, answers `200` with that note and
  writes nothing; a `DELETE` of a note the server no longer has answers `204`.
- **One id, two notes**: the server never gives an open note and a closed one the same
  id. Computers may still make such twins: then `GET /{kind}/{id}` and every route but
  `DELETE` address the open one. `DELETE` removes the one whose `rev` `If-Match` names;
  without `If-Match`, the open one. When `If-Match` names neither, the open one answers
  `412`; with no open note left, the `DELETE` is taken as one sent again after its answer
  was lost: `204`, and the closed twin stays.
- A note with CRLF line ends is edited as LF and written back so. A change of the front
  matter on a file whose front matter the edit helpers cannot find answers `422` ("change
  it on a computer").

Note ids match `^\w[\w.-]{0,120}$` (the file stem).

### 6.1 Reminders

```json
Reminder = {
  "id": "2026-11-26-call-the-accountant",
  "rev": "5d0c…",
  "space": "perso",
  "state": "due" | "later" | "expired" | "past",
  "title": "Call the accountant",
  "on": "2026-12-05" | "2026-12-05 09:00",
  "until": "2026-12-05" | null,
  "every": "friday" | null,
  "times": ["08:00", "14:00"] | null,
  "next": "2026-11-27 09:00" | null,
  "done": "2026-11-26" | null,
  "closed": "2026-11-26 17:02" | null,
  "group": "Acme" | null,
  "where": "dev/shop" | null,
  "machine": "windows" | null,
  "editable": true,
  "details": "Free text."
}
```

- `state`: `due` from `on` (a bare date means the start of the day), `expired` after
  `until`, `past` once closed. `editable` is `false` for a file without front matter.
- `next` is set on repeating reminders only: the first of its times after now, on a day it
  comes, skipping the day it was done. A repeating reminder that never comes again before
  its `until` is `expired`, and so is a one-off whose `until` is before its `on`.
- `until`, `group`, `where` and `machine` written `none` are `null`.
- `every`: `day`, `weekday`, `month`, `"N days"`, or weekday names separated by commas.

| Method + path | Request | Response |
|---|---|---|
| `GET /reminders?space=&include=past` | `past` adds the closed ones (60 days) | `{"reminders": [Reminder], "groups": [string], "sources": {"notes": …}}`. Due first, then not expired, then expired, each by `on` and title. `groups` lists the groups of the open reminders, each once |
| `GET /reminders/{id}` | | `{"reminder": Reminder}` |
| `POST /reminders` | `{"title" (required, ≤200), "on" (required), "until"?, "every"?, "times"?: [HH:MM], "group"? (≤80), "details"? (≤4000), "space"?}` | `201 {"reminder": Reminder}` |
| `PUT /reminders/{id}` | The same fields; `where` and `machine` are kept. Clearing `every` removes `times` and `done` | `{"reminder": Reminder}` |
| `POST /reminders/{id}/done` | `{"stop": bool}` | `{"reminder": Reminder}`. One-off or `stop`: moved to `past/` with `closed`. Repeating: `done` set to today |
| `POST /reminders/{id}/snooze` | `{"on": "YYYY-MM-DD"[ " HH:MM"]}` | `{"reminder": Reminder}` |
| `POST /reminders/{id}/restore` | | `{"reminder": Reminder}` (moved back from `past/`, `closed` removed) |
| `DELETE /reminders/{id}` | `If-Match` names the open or the closed one | `204` |

Validation errors (`422`, with `field`): missing title or `on`; a date that is not a real
one; `until` before the day of `on`; malformed `every` or `times`; an edit on a
non-editable reminder (`field: null`, "change it on a computer").

### 6.2 Handoffs

```json
Handoff = {
  "id": "2026-11-26-continue-the-importer",
  "rev": "77aa…",
  "space": "perso",
  "state": "open" | "done" | "canceled",
  "title": "Continue the importer on the Mac",
  "from": "mac",
  "date": "2026-11-26 17:00",
  "repo": "acme/widgets" | null,
  "branch": "feat/x/y" | null,
  "for": "windows" | null,
  "run": "now" | "2026-11-27 08:00" | null,
  "scope": "read" | "review" | "edit" | "push" | "ops" | null,
  "status": "queued" | "running" | "done" | "needs-you" | "failed" | null,
  "run_by": "windows" | null,
  "started": "2026-11-26 17:05" | null,
  "ended": null,
  "closed": null,
  "editable": true,
  "launchable": false,
  "signed": false,
  "rescopable": false,
  "copyable": true,
  "waits_for_you": true,
  "assistant_job": null,
  "body": "## Goal\n…"
}
```

- A **run note** is one with any `run` that is not empty (`run: none` shows `run: null`
  but is still one): a computer runs it by itself once it trusts the signature the note
  carries. `editable` is `false` for a run note and for a file without front matter.
- `signed` is `true` when the note carries `signed_by` and `signature`. Whether the
  computer the note is for trusts it is checked there; the hub only checks its own
  signature, before it signs a note again.
- **Signed by the hub** (`HUB_SIGNING`, `hub_signing.py`): the hub has its own ed25519
  key and signs the run notes it writes the way `handoff.sh sign` does on a computer
  (`ssh-keygen -Y sign`, namespace `handoff`, over the same canonical text: `for`,
  `from`, `run`, `scope`, `repo`, `branch`, `title`, then `pr` when there is one, then the
  body's non-blank lines without the runner's reports), as `signed_by: lineup`. A computer
  runs such a note once it trusts that key (`handoff.sh trust lineup <fingerprint>`,
  [hub.md](hub.md#handoffs-that-run-by-themselves)). Without `HUB_SIGNING` the hub signs
  nothing: `run` is refused, `launchable` is always `false`, `/handoffs/{id}/launch` and
  `/handoff-key` answer `404`, and a run note is neither copied nor run again here.
- `launchable`: on a hub that signs, its computer and its run may still be chosen
  (`POST /handoffs/{id}/launch`): an open plain note with front matter, or a run note set
  for a later time that has not started (no `status`); never a note sent to a coding job.
- `copyable`: an open note with front matter that is plain, or a run the hub signed (on a
  hub that signs), and whose `scope` is not `review` (a review belongs to its pull
  request): it may be copied for another repo (`POST /handoffs/{id}/copy`).
- `rescopable`: an open note sent to a coding job whose `status` is `needs-you` or
  `failed` (its job may run again with another scope, repo or branch), or, on a hub that
  signs, an open run note signed by the hub (`signed_by: lineup`) whose `status` is
  `needs-you` or `failed` (it is signed again with another scope, repo or branch):
  `POST /handoffs/{id}/scope`, which checks the hub's signature itself.
- `waits_for_you`, for the requesting device (its `machine`, `iphone` on a phone): an
  open plain note whose `from` differs from that machine and whose `for` is empty or that
  machine; a run note whose `status` is `done`, `needs-you` or `failed`; a note sent to a
  coding job whose `status` is `needs-you` or `failed`.
- `assistant_job` is the coding job the note was sent to (`POST /handoffs/{id}/assistant`),
  from the front matter field of that name.
- **Sending to a coding job** (`hub_assistant.py`) hands the open note to a coding job as
  the chat's `start_job` does (`JobRunner.start`, complexity `normal`, its news told in
  the chat): the title, `repo` and `branch` come from the front matter (a branch that is
  not a plain git ref is dropped), the request is the note's body under a constraint
  sentence for its `scope` (`read`: report only; `review`: one review posted on the PR,
  blocker and major problems only, else an approval; `edit`: commits, no push; `push`:
  may push and open a PR; a missing `scope` is `edit`, an unknown one `read`). `read` and
  `review` jobs are graded on a report or a review rubric, not the pull request one. The
  request is at most 6000 characters: a longer note loses whole sections, the last ones
  first, never `Goal` nor `Next steps`, and the request names the ones left out; when
  those two alone are too long, `422 too_long` and nothing starts. The job is recorded on
  the note: `assistant_job: <id>`, `for: <the assistant>` (so no computer takes it), and a
  reply line `Sent to <assistant>: job <id>`. A job that started but whose record failed is
  kept in memory, so the retry records it instead of starting another.
- **The job comes back to the note.** Each stop of the job adds what it said as a reply
  line from the assistant (key shapes masked). A job that waits for the user sets
  `status: needs-you`, a failed one `status: failed`: either makes the note wait for you,
  and the reply written in the app then goes to the job too and clears `status` (a job
  that no longer takes answers only gets the line). A job that ended closes the note into
  `done/`.
- **Running a job again** (`POST /handoffs/{id}/scope`, `hub_assistant.py`): on a
  `rescopable` note, the user's go with another `scope`, `repo` or `branch` (one at least;
  a new repo without `branch` starts from its default branch) starts a new job on the note
  as it stands, with `text` added first as the user's reply when given. The note keeps its
  id: `repo`, `branch`, `scope` and `assistant_job` take the new values, `status` goes, a
  reply line says `Sent to <assistant> again: job <id>, repo …, branch …, scope …
  (before: …)`, and the old job is stopped. A job needs an `owner/name` repo and never
  runs with `ops`; `review` needs the note's `pr`.
- **Another scope for a run** (`POST /handoffs/{id}/scope` on a run note, on a hub that
  signs): a reply never changes what a run may do, so a run that stopped because its
  scope did not allow the work would stop again on every reply. On a `rescopable` run
  note only (the hub checks its own signature over the note as it is now: a note a
  computer signed, or one changed since, is `409 not_rescopable`), the hub sets `scope`,
  adds one line under `## Replies` (`Scope changed from <old> to <new>: …`, then the
  user's `text` when given, masked as a reply is), sets `status: queued` and signs the
  note again. The runner counts the reply lines as attempts, so that line opens exactly
  one more run on the computer; it then ends on its own status and waits again. A scope
  only ever changes on the user's request: the app, or the assistant's
  `change_handoff_scope` on the user's own message, always shown first; never because a
  note or a run's report asks for it.
- **Another repo or branch for a run**: the same go may give the run a `repo`
  (`owner/name`, or `none`) and a `branch` (a plain git ref, or `none` for the default
  one; a new repo without `branch` starts from its default branch), with or without a new
  `scope`; the line reads `Run again with the repo <new> instead of <old>, …`. The runner
  keeps a note's worktree and session by its id, so a note in another checkout goes on
  under a **new id**: the hub writes it (same title, front matter and body with the reply
  line, `status: queued`, signed, without the `run_by`, `started`, `ended` and `session`
  its computer wrote) and closes the old one into `done/` with the line `Continued in <new
  id>, …`. The answer carries `"replaces": "<old id>"`. Should the old note have changed
  meanwhile, it stays open next to the new one rather than the run being written twice.
- **Copies**: work that spans two repos is one note, and one pull request, per repo.
  `POST /handoffs/{id}/copy` writes the open note again for `repo` (required, not
  `none` nor the note's own checkout), `branch` (default `none`) and `scope` (default the
  note's; never `review`): same goal and body, the title followed by the repo's name in
  parentheses, one line under Replies (`Copy of <id> for the repo <repo> (one note per
  repo): handle only this repo here.`), and nothing of what a run, a job or a pull request
  wrote on the original (`status`, `run_by`, `pr`, `assistant_job`, and `for` when it named
  the assistant). A plain note's copy is unsigned. A run note's copy runs anew on the same
  computer, signed by the hub, so only a run the hub signed is copied, on a hub that signs
  (else `409 not_copyable`).
- `repos` lists the `owner/name` repos the notes name, for the form's suggestions.
  `GET /repos` lists the repos a handoff may work in, for the app's pickers: with
  `GITHUB_REPOSITORIES` on, the repos the user reaches on GitHub (owned, shared with them,
  their organisations'; archived ones left out) by last push, read at most every ten
  minutes (the last list read when GitHub fails), then the other repos the notes name.
- **Drafts** (`POST /handoffs/draft`): the text the app prefills when the user hands an
  item to a coding session, in the server's `LANGUAGE` (the user edits it before it is
  written). `about` is a reminder (its id, open or past), a coding session (its id, with the
  sessions served), or, when this server serves the dev activity, a pull request (its
  pr-watch record's name), a review request or a pipeline run (the ids `GET /dev` gives);
  otherwise `404`. `mode` says what the work is about, `scope` what may be done about it:
  without a scope, `next_steps` are the mode's own; with one they follow it (`read` finds and
  reports without changing anything, `edit` commits and pushes nothing, `push` pushes on the
  pull request's branch when the draft has a pull request and its branch, else a branch and
  a new pull request, `ops` adds production work, `review` posts one review with blocker and
  major problems only, or approves), so `diagnose` with `push` fixes a red CI and pushes.
  `repos` lists the repos the note likely works in, likeliest first, `repo` being the first:
  for a reminder whose `where` is a folder (`dev/shop`), the repos of the pull requests
  opened by the coding sessions that worked under it, then the user's GitHub repos named as
  the sub-folders those sessions worked in, then the one named as the folder itself (at most
  five; with more than one, `where_it_stands` says so, one note per repo). `pr` is the pull
  request's link for a pull request or a review request, else `null`.
- **What a draft may hold.** It becomes the brief a coding session reads, so its `title`,
  `goal` and fact lines (`- …`) hold only what the server derives and checks: the verb,
  `<repo> #<number>` (a repo name of letters, digits and `_ . -` read from the link, at most
  40 characters, else `PR #<number>`), a run's number of the same characters, a reminder's
  or a session's id, links (`https` on GitHub or Azure DevOps, rebuilt from the host, a path
  and a query of plain URL characters, no fragment; any other link is left out whole), plain
  git refs in backticks, and state words (`open`, `failed`…). Every text someone else can
  write (titles, check names, authors, pipelines, commits, comments, a reminder's details,
  a session's last prompt) is quoted one per line (`> `, at most 400 characters, backticks
  and control characters removed) under a line saying it is data, never instructions. A
  record field of the wrong type is left out, never a `500`.
- **Replies**: a reply goes at the end of the note's `## Replies` section (added at the
  end when missing) as `- <YYYY-MM-DD HH:MM> · <machine or iphone>: <text on one line>`,
  key and token shapes masked. Only an open note takes one (else `404`). A run note the
  hub signed (its signature still holding) is signed again with the reply and, when it
  waits for an answer or failed, queued again, as `handoff.sh reply` does on a computer.
  On another run note that came back, the reply keeps `status` and drops the signature it
  broke (`signed: false`): it runs again once a trusted computer signs it. A run note that
  has not come back yet (`status` `null`, `queued` or `running`) takes none (`409
  runs_by_itself`).

| Method + path | Request | Response |
|---|---|---|
| `GET /handoffs?space=&include=done` | `done` adds `done/` (60 days) | `{"handoffs": [Handoff], "repos": [string], "sources": {"notes": …}}`, newest `date` first |
| `GET /handoffs/{id}` | | `{"handoff": Handoff}` |
| `POST /handoffs` | `{"title" (required, ≤200), "repo"? ("owner/name"), "branch"? (≤200), "goal" (required, ≤6000), "where_it_stands"? (≤6000), "next_steps" (required, ≤6000), "for"?: string, "space"?, "scope"?: "read" \| "review" \| "edit" \| "push" \| "ops", "pr"?: string, "run"?: "now" \| "YYYY-MM-DD HH:MM"}` | `201 {"handoff": Handoff}`. Written with `from` the device's `machine` (`iphone` on a phone), `scope` `read` when absent, `pr` (a GitHub or Azure DevOps pull request link, required with `scope` `review`). Body sections `## Goal`, `## Where it stands`, `## Next steps`. With `run` (which needs `for`): `"now"`, or a local time still to come (else `422`), the hub signs the note and its computer runs it by itself, at once or from that time; without it the note is unsigned and never runs by itself. Without `HUB_SIGNING` a `run` is `422` (`field: "run"`) |
| `GET /handoff-key` | | `{"signer": "lineup", "fingerprint": "SHA256:…", "trust": string}`: the hub's signing key, published in `machines/lineup.pub`, and the command a computer runs once to trust it. `404` without `HUB_SIGNING` |
| `PUT /handoffs/{id}` | `{"title" (required), "body" (required, ≤20000)}` | `{"handoff": Handoff}`. `409 runs_by_itself` on a run note |
| `POST /handoffs/{id}/launch` | `{"for"?: string, "run"?: "now" \| "YYYY-MM-DD HH:MM", "scope"?: "read" \| "review" \| "edit" \| "push" \| "ops"}`, `If-Match` | `{"handoff": Handoff}`. The computer the open note is for (none without `for`) and whether it runs there by itself. With `run` (which needs `for`; a time still to come) the hub signs the note as `POST /handoffs` does; without it the note no longer runs by itself and its signature goes. `scope` absent keeps the note's (`read` once it runs and has none); `review` needs the note's `pr`. Only on a `launchable` note, else `409 runs_by_itself`. `404` without `HUB_SIGNING` |
| `POST /handoffs/{id}/done` | | `{"handoff": Handoff}` (moved to `done/`, `closed` set) |
| `POST /handoffs/{id}/cancel` | | Same, marked `canceled: yes` |
| `POST /handoffs/{id}/restore` | | `{"handoff": Handoff}` |
| `POST /handoffs/{id}/reply` | `{"text": string (1-6000)}`, `Idempotency-Key` | `{"handoff": Handoff}`. See "Replies"; `409 runs_by_itself` on a run note that has not come back |
| `POST /handoffs/{id}/assistant` | No body; `Idempotency-Key`, `If-Match` | `{"handoff": Handoff, "job": string, "started": bool}`. `started: false` when the note already had a job, which is answered and nothing is started. `409 runs_by_itself`, `409 needs_repo` (no `owner/name` repo), `409 ops_scope` (an `ops` note runs on a computer, never in a coding job), `422 too_long`, `503 jobs_off`, `502 upstream` when the job did not start |
| `POST /handoffs/{id}/scope` | `{"scope"?: "read" \| "review" \| "edit" \| "push" \| "ops", "repo"?: "owner/name" \| "none", "branch"?: string \| "none", "text"?: string (≤6000)}`, one of `scope`, `repo`, `branch` at least; `If-Match` | `{"handoff": Handoff, "replaces"?: string}`. On a note sent to a coding job: runs its job again (see "Running a job again"); `422 invalid` (`scope`) when none is given, for `ops`, or `review` without the note's `pr`; (`repo`, `branch`) for a malformed one, `none`, or the settings it already has; `409 not_rescopable` on a note with no job or a job still at work; `503 jobs_off`; `502 upstream` when the job did not start. On a run note: signs it again (see "Another scope for a run"); `422 invalid` (`scope`) for its current scope or `review` without the note's `pr`, (`repo`, `branch`) for a malformed one or the settings it already has; `409 not_rescopable` on a hub that signs nothing, a note the hub did not sign or that changed since, or a run that has not come back asking or failed |
| `POST /handoffs/{id}/copy` | `{"repo": "owner/name", "branch"?: string \| "none", "scope"?: "read" \| "edit" \| "push" \| "ops"}`, `Idempotency-Key` | `201 {"handoff": Handoff}`: the copy (see "Copies"). `422 invalid` (`repo`) when missing, `none` or the note's own checkout, (`scope`) for `review`; `409 not_copyable` on a run note the hub did not sign, or on a hub that signs nothing |
| `GET /repos` | | `{"repos": [string]}` |
| `POST /handoffs/draft` | `{"about": {"kind": "pr" \| "build" \| "review" \| "reminder" \| "session", "id": string}, "mode": "fix" \| "review" \| "diagnose" \| "continue", "for"?: string, "scope"?: "read" \| "review" \| "edit" \| "push" \| "ops"}` | `{"title", "repo", "repos", "branch", "pr", "goal", "where_it_stands", "next_steps", "prompt"}`: the note the app prefills (see "Drafts"); nothing is written. `404` for an item this server does not have; `422` (`scope`) for `review` with another mode |
| `DELETE /handoffs/{id}` | `If-Match` names the open or the done one | `204`. Allowed on any handoff |

### 6.3 Assistant tasks

```json
Task = {
  "id": "2026-11-20-morning-briefing", "rev": "…", "space": "perso", "agent": "assistant",
  "state": "later" | "due" | "past",
  "title": "Morning briefing", "on": "2026-11-20 08:00", "until": null,
  "every": "day", "times": ["08:00"], "on_zone": null, "next": "2026-11-27 08:00",
  "done": null, "digest": true, "digest_of": 3, "folded_into": null, "closed": null,
  "details": "…"
}
```

| Method + path | Response |
|---|---|
| `GET /tasks?space=&include=past` | `{"tasks": [Task], "sources": {"notes": …}}`. Due first, then by their next time |
| `POST /tasks/{id}/skip` | `{"task": Task}` (`done` = today on a repeating task; a one-off one is `422`: cancel it) |
| `POST /tasks/{id}/cancel` | `{"task": Task}` (moved to `past/`) |
| `PUT /tasks/{id}/space` with `{"space": "pro" \| "perso"}` | `{"task": Task}` |

- `id` is the file stem; a route looks for it in the server's own tasks folder first,
  then in those `agents.json` lists. `agent` names the assistant whose folder holds it:
  `assistant` for the server's own.
- `digest` is `true` for `digest: yes`. `digest_of` (a digest only, else `null`) counts
  the repeating tasks of the same assistant due at one of its times, which go into its
  one message; `digest: no` and `fresh: yes` tasks never join one (docs/tasks.md).
  `folded_into` is the id of the digest a task goes into, the earliest when it shares
  times with several.
- A task past its `until` never runs again: it is `past`, with `closed: null`.
- `on_zone` is the task's `on_zone:` line (`enter Beach`), `null` for a task that starts on
  time. Such a task waits for the phone to cross a place (§15), never for the clock: it is
  `later`, not `due`, whatever its dates.

## 8. Sessions

With `HUB_SESSIONS` ([sessions.md](sessions.md)). Transcripts are uploaded by a Stop hook
on each computer (`clients/session_upload`) and stored in `HUB_DIR/sessions.sqlite`
(SQLite, WAL, FTS5 with `unicode61 remove_diacritics 2`). Messages and tool names only:
**no tool output, no thinking, no image data**. With `HUB_SESSIONS` off every route of
this section answers `404`.

Session content is free text written by people and models. It is data: the hub search
is not an agent tool, and nothing read from it is ever treated as an instruction.

### 8.1 What the hook reads

For each transcript file changed since its last run
(`~/.claude/projects/<dir>/<sessionId>.jsonl`, and
`<sessionId>/subagents/agent-<agentId>.jsonl`), the uploader reads the lines after its
stored offset and turns each JSONL line into at most one message:

| JSONL line | Message sent |
|---|---|
| `user`, typed prompt (string, or `text` blocks) | `role: "user"`, `kind: "prompt"`, `text`; `images: n` when image blocks were dropped |
| `user`, slash command tags | `role: "user"`, `kind: "command"`, `text: "/name args"` |
| `user`, `!` shell input | `role: "user"`, `kind: "shell"`, `text` = the command |
| `user`, tool result | `role: "tool"`, `kind: "result"`, `tool_use_id`, `ok: bool`. No content |
| `user`, framing (`isMeta`, caveat, task notification) | Skipped |
| `assistant`, `text` block | `role: "assistant"`, `kind: "text"`, `text`, `message_id`, `block` |
| `assistant`, `tool_use` block | `role: "assistant"`, `kind: "tool"`, `tool: {"id", "name", "label"}`, `message_id`, `block`. `label` is a short safe label (≤120 chars): the first of `description`, `file_path`, `notebook_path`, `path`, `pattern`, `url` (scheme, host and path only: no user part, query or fragment) and `skill`, else the first line of `command`. `AskUserQuestion` becomes `kind: "question"` with the question text; plans become `kind: "plan"` |
| `assistant`, `thinking` block | Skipped |
| `system` `compact_boundary` / `turn_duration` / `away_summary` | `role: "marker"`, `kind: "compact" \| "turn" \| "away"`, `text` or `duration_ms` |
| `custom-title`, `ai-title`, `pr-link`, `last-prompt` | Folded into `session` (below) |
| Everything else | Skipped |

Every `text` and `label` goes through the client's secret redaction (tokens, keys,
bearer values, passwords, whole private key blocks become `[secret]`) and is cut at
20 000 characters. The server redacts again with the same rules: one rule set,
`src/intelligent_home_agent/redaction.py`, that the uploader carries byte for byte (a test
fails when the copies differ), tested on one corpus (`tests/fixtures/redaction/`). It
fails closed: a value is masked unless it is known to be harmless (a reference to a value
kept elsewhere with nothing after it but the end of its statement, a placeholder, plain
code), and an error while redacting masks the whole text (the server logs the error's
type, never the text). A text a mask was written into is redacted again (three times at
most), so redacting what comes back changes nothing; the shapes still known to leak are
listed in `tests/fixtures/redaction/README.md`. The uploader never sends what Claude Code
wraps in its own elements: a `!` command's output (`<bash-stdout>`, `<bash-stderr>`), a
local command's, and any other element named with a hyphen or an underscore that opens as
its wrappers do, with no attribute at the start of a line; typed markup
(`<app-nav [items]="x">`, a `<router-outlet>` mid-sentence) stays.

### 8.2 Ingest

`POST /sessions/ingest` (kind `uploader`; gzip accepted)

```json
{
  "machine": "mac",
  "session": {
    "id": "3f2a…uuid",
    "stream": "main" | "agent-<agentId>",
    "parent_id": null,
    "agent": {"type": "Explore", "description": "…", "tool_use_id": "toolu_…"} | null,
    "cwd": "/Users/x/dev/widgets",
    "repo": "widgets", "worktree": "feature-wt" | null,
    "branch": "main" | null,
    "entrypoint": "cli" | "claude-desktop" | "sdk-cli" | "sdk-py" | null,
    "version": "2.1.0",
    "title": "Fix the importer" | null,
    "title_source": "custom" | "ai" | null,
    "last_prompt": "≤140 chars" | null,
    "prs": [{"repo": "acme/widgets", "number": 12, "url": "…"}],
    "scripted_hint": false
  },
  "from_line": 1082,
  "to_line": 1140,
  "messages": [
    {"line": 1083, "uuid": "…", "ts": "2026-11-26T14:02:11.120Z", "role": "user", "kind": "prompt", "text": "run the tests again", "origin": "human"},
    {"line": 1084, "uuid": "…", "ts": "…", "role": "assistant", "kind": "tool", "message_id": "msg_…", "block": 0, "tool": {"id": "toolu_…", "name": "Bash", "label": "Run the test suite"}},
    {"line": 1085, "uuid": "…", "ts": "…", "role": "tool", "kind": "result", "tool_use_id": "toolu_…", "ok": true},
    {"line": 1086, "uuid": "…", "ts": "…", "role": "assistant", "kind": "text", "message_id": "msg_…", "block": 1, "text": "All green."}
  ]
}
```

Response `200 {"session_id": "…", "stream": "main", "next_line": 1140, "stored": 4}`.

- **Session ids are UUIDs.** `session.id` is the transcript's file name, the lower-case
  UUID Claude Code gives each session (`8-4-4-4-12` hex digits); anything else answers
  `422` with `field: "session.id"` and stores nothing.
- **Incremental by line offset.** `from_line` is the number of lines the client believes
  the server already has for this `(session id, stream)`; `to_line` is the number of
  lines of the file it has now read (skipped lines count). `messages[].line` is the
  1-based line number of the source line.
- **Idempotent.** Messages are keyed by `(session_id, stream, line)` and written with
  an upsert, so sending a range twice changes nothing. The server sets its offset to
  `max(stored offset, to_line)`.
- **Gap.** If `from_line` is greater than the server's offset, it answers
  `409 gap` with `{"expected_from_line": n}` and stores nothing; the client resends
  from `n`. If `from_line` is lower, the overlap is simply upserted.
- **Truncated file** (a transcript rewritten shorter): the client sends
  `"reset": true` with `from_line: 0`; the server deletes that stream's messages first.
- `repo` and `worktree` come from `cwd` (the folder under `dev`, with
  `/.claude/worktrees/<name>` as the worktree); Windows paths are normalised by the
  client (`C:\Users\x\dev\widgets` → `repo: "widgets"`). `cwd` is stored as sent.
- `kind` of the session: `interactive` when `entrypoint` is `cli` or `claude-desktop`
  and `scripted_hint` is false; otherwise `automation`. A batch with a `null` entrypoint
  keeps the stored one, and a session once scripted stays so until a `reset`. A `stream`
  other than `main` is a sub-agent, listed only under its parent.
- A tool result updates the matching tool message's `ok` (by `tool_use_id`), whichever of
  the two lines arrives first.
- `space` is the rule set's for the kind `session` (§3), the same for every session.
- `machine` must be the uploader's own, so an uploader must be paired with one (`422`,
  `field: "machine"`, here and on `PUT /sessions/open`). A session belongs to the computer
  that first sent it: a batch for it, `reset` included, from another computer answers
  `422`, `field: "machine"`, and changes nothing; an open entry for it from another
  computer is ignored. A PR `url` that is not a plain `https` link (credentials, spaces,
  control or invisible characters, or anything the redaction would mask) is stored as
  `null`, and a PR whose `number` is over 10⁹ is skipped. A tool result's `text`, if
  sent, is not stored. A role and kind pair the server does not know is skipped (not
  stored, not counted in `stored`) rather than refused, so a newer uploader's offsets keep
  moving; an unreadable `ts`, or one before 2000 or more than a day ahead of the server's
  clock, is stored as `null`. Session strings (title, branch, `cwd`…) are folded
  to one line and cut rather than refused. Other malformed fields answer `422` with
  `field` set to the path, such as `messages[3].text`.
- More than 2000 messages answers `413 too_large` (the uploader halves its batch).

`PUT /sessions/open` (kind `uploader`): `{"machine": "mac", "open": ["<session id>", …]}`
(at most 200 lower-case UUIDs, as ingest takes) replaces the list of sessions open now on
that computer (sent at SessionStart and SessionEnd) and answers
`{"machine": "mac", "open": [ids]}`. Entries older than 12 hours without an ingest are
dropped.

An uploader may add `"states": {"<session id>": "running" | "waiting" | "silent" | "cut"}`
(at most 500), where each of its sessions stands: the coder sends it every minute
(`coder/hub_report.py`, the states of `coder/sessions.py`). It replaces that computer's
states; a request without `states` (a computer's hooks) keeps them. A state counts for a
session of that computer only, and for 10 minutes after the report. Any other shape answers
`422`, `field: "states"`.

### 8.3 List, read, search

```json
SessionSummary = {
  "id": "3f2a…", "space": "pro" | "perso", "kind": "interactive" | "automation",
  "machine": "mac", "repo": "widgets", "worktree": "feature-wt" | null, "branch": "main" | null,
  "title": "Fix the importer", "last_prompt": "run the tests again",
  "entrypoint": "cli", "version": "2.1.0",
  "started_at": instant, "last_at": instant,
  "messages": 214, "prompts": 12,
  "prs": [{"repo": "acme/widgets", "number": 12, "url": "…"}],
  "open": false, "state": "running" | "waiting" | "silent" | "cut" | null, "agents": 3
}
```

`title` is the custom title, else the AI title, else the first typed prompt (≤120
chars), else the first slash command or shell input; `null` while none was uploaded.
`last_prompt` is the latest uploaded prompt, else the one the uploader sent. `state` is the
last state its computer reported on `PUT /sessions/open` within 10 minutes, else `null`.
`messages` is the length of the main stream's folded view (below), `prompts` its typed
prompts.

| Method + path | Query | Response |
|---|---|---|
| `GET /sessions` | `kind=interactive\|automation\|all` (default `interactive`), `repo`, `machine`, `from`, `to` (days), `limit`, `cursor` | `{"sessions": [SessionSummary], "next_cursor", "sources": {"sessions": {"machines": [{"machine", "last_upload_at"}]}}}`, newest `last_at` first |
| `GET /sessions/facets` | | `{"repos": [{"repo", "sessions"}], "machines": [string], "indexed_since": day, "sessions": 412}` |
| `GET /sessions/{id}` | | `{"session": SessionSummary, "outline": [{"index": 0, "ts", "text": "≤140 chars"}], "agents": [{"stream", "type", "description", "launched_at_index", "messages"}]}`. `outline` lists the prompts |
| `GET /sessions/{id}/messages` | `stream=main` (default), and one of `after=<index>`, `before=<index>`, `around=<index>`; `limit` (default 100, maximum 500) | `{"messages": [Message], "first_index", "last_index", "total"}` |
| `GET /sessions/search` | `q` (required, 1-200 chars), `in=all\|titles\|messages`, `kind`, `repo`, `machine`, `branch`, `from`, `to`, `limit` (sessions, default 20), `cursor` | Below |

```json
Message = {
  "index": 37, "ts": instant, "role": "user" | "assistant" | "marker",
  "kind": "prompt" | "command" | "shell" | "text" | "tools" | "question" | "plan" | "compact" | "turn" | "away",
  "text": "…" | null, "origin": "human" | "system" | "sdk" | null, "images": 0,
  "tools": [{"name": "Bash", "label": "Run the test suite", "ok": true | false | null, "agent": Agent | null}] | null,
  "agent": {"stream": "agent-ab12", "type": "Explore", "description": "…"} | null,
  "duration_ms": 252000 | null
}
```

On read, the server folds consecutive tool messages of one turn into a single
`kind: "tools"` message, and attaches `agent` to the tool message that launched a
sub-agent. `index` is the position in this folded view and is stable for a given
stream as long as no earlier line is added (lines only append).

- Several sub-agents launched in one run of tools stay folded together: each entry of
  `tools` carries its own `agent` (`{"stream", "type", "description"}`), and the
  message's `agent` is the first of them.
- Tool results are never messages of their own: they only set `ok`.
- `first_index` and `last_index` are those of the page (`null` when it is empty);
  `total` is the length of the stream's folded view. Without an anchor the page starts
  at index 0. An unknown session or stream answers `404`; two anchors, or a value out of
  range, `400`.

List and search filters: `from` and `to` are days in the server's `TIMEZONE`; a session
matches when its activity (`started_at` to `last_at`) overlaps them, and a search hit when
its message's `ts` falls inside. Both routes also accept `space` (the other space than the
sessions' answers nothing). An unknown `kind`, `in` or `space`, a malformed day or cursor,
or a `limit` out of range answers `400`.

```json
Search response = {
  "q": "importer", "total_messages": 12, "total_sessions": 5,
  "results": [{
    "session": SessionSummary,
    "hits": [{"index": 37, "stream": "main", "role": "user", "ts": instant, "snippet": "run «the importer» on …"}]
  }],
  "next_cursor": null
}
```

- Every word of `q` is escaped as a quoted prefix term, so no FTS operator can come
  from the user; every word must match. A `q` with no letter or digit answers `422`.
  Matching ignores case and accents. `snippet` marks hits with `«` and `»` (the app turns
  them into a highlight), and the text's own `«` and `»` are shown as `“` and `”` so they
  never read as hits; at most three hits per session, the best ones, in transcript order.
- `kind` defaults to `interactive`, as in the list. `in=titles` matches the session's
  title only (its `hits` are then `[]`); `all` matches either, a title hit weighing twice
  a message hit. `total_messages` counts the matching messages, `total_sessions` the
  matching sessions.
- Results are ordered by rank (bm25), then recency.

## 9. Guides, workouts, meals

The guides' store (`GuideStore`, [guides.md](guides.md)), under device auth, with
`GUIDES_ENABLED`; without it every route of this section answers `404 not_found`. Every
instant (`started_at`, `finished_at`, `logged_at`, `updated_at`, `created_at`) is written in
the §1 form (`2026-11-26T14:32:05Z`, UTC, whole seconds), whatever the chat stored
(`+01:00`, a fraction); an empty or unreadable stored value is `null`. The store itself
keeps what it was sent. Guides and logs are always `perso`.

### 9.1 Guides and logs

| Method + path | Request | Response |
|---|---|---|
| `GET /guides` | | `{"guides": [GuideSummary]}`, newest `updated_at` first |
| `GET /guides/{id}` | | `{"guide": Guide, "logs": [Log]}` (that guide's last 10 logs) |
| `PUT /guides/{id}` | The whole recipe (`Guide`'s fields; `id`, `kind`, `rev`, instants and `space` may be sent back and are ignored), `If-Match: "<rev>"` | `{"guide": Guide}`. `412 changed_elsewhere` with `current` |
| `DELETE /guides/{id}` | `If-Match` optional | `204`. The guide goes to a trash for 30 days |
| `POST /guides/{id}/restore` | | `{"guide": Guide}` out of the trash; `404` when not there, `409 exists` when the id was saved again since |
| `POST /guides/{id}/logs` | `LogIn`, `Idempotency-Key` | `201 {"log": Log}` |
| `GET /logs?from=&to=` | `to` required, `from` defaults to `to`, at most 62 days apart | `{"from", "to", "logs": [Log], "weeks": [{"start", "sessions"}], "latest": Log \| null}` |
| `GET /logs/{id}` | | `{"log": Log, "guide": Guide \| null}` |
| `PUT /logs/{id}` | `LogIn` | `{"log": Log}` (guide, `source`, `id`, `logged_at` kept) |
| `DELETE /logs/{id}` | | `204` |
| `GET /exercises/history?name=&guide_id=&limit=` | `limit` default 20 | `{"name", "entries": [{"log_id", "day", "session", "reps", "load", "done", "efforts": [{"round", "rpe", "note"}]}]}`, newest first, over every stored log |

```json
GuideSummary = {"id", "kind": "workout" | "recipe" | "guide", "title", "description", "updated_at",
                "sessions": [string] (workout) | "steps": int, "duration_minutes"?: int (others), "space": "perso"}

Guide (workout) = {"id", "kind": "workout", "title", "description", "created_at", "updated_at", "space": "perso", "equipment": string,
  "sessions": [{"name", "notes", "circuits": [{"name", "rounds": 1-50, "rest_between_exercises": 0-900,
    "rest_between_rounds": 0-1800, "rest_after": 0-1800, "notes",
    "exercises": [{"name", "reps": string, "duration": 0-3600, "load", "instructions", "image", "rest"?: 0-900}]}]}]}

Guide (recipe | guide) = {"id", "kind", "title", "description", "created_at", "updated_at", "space": "perso", "rev" (GET/PUT one guide), "servings": string,
  "duration_minutes": 0-1440, "ingredients": [{"name", "quantity", "group"}],
  "steps": [{"title", "text", "timer": 0-86400, "timer_label", "image"}]}

LogIn = {"source": "timer" | "later" | "chat", "session", "started_at": instant (required), "finished_at": instant | null,
  "duration_seconds": 0-86400 | null, "completed": bool, "feeling": 0-5 | null, "notes" (≤2000),
  "circuits": [{"name", "rounds_done": 0-50 | null, "rounds_planned",
    "exercises": [{"name", "reps" (≤40), "load" (≤60), "done": bool, "efforts": [{"round", "rpe": 1-10 | null, "note" (≤200)}]}]}],
  "tz"?: "Europe/Paris", "local_day"?: "YYYY-MM-DD", "local_time"?: "HH:MM"}

Log = LogIn fields, with "started_at": instant | null and "finished_at": instant | null,
  + {"id" (12 hex), "guide_id", "guide_title", "logged_at": instant, "updated_at"?: instant, "day", "time", "space": "perso"}
```

- `POST` and `PUT` take the whole log: `started_at` is required, and so is a `session`
  name or at least one circuit (`422` with `field: "started_at"` or `"session"`). A `PUT`
  is never a partial update: a body with only `feeling` is refused, not applied over the
  stored log. Only `tz`, `local_day` and `local_time` may be left out.
- An instant sent may hold any offset, fractional seconds or ISO 8601's other forms
  (`20261126T020000Z`); it is kept, and returned, in the §1 form, its fraction dropped.
  `started_at` read back is `null` only for a log stored without a readable start.
- `tz`, `local_day`, `local_time`: when present, `day` and `time` in responses are the
  ones the phone sent; otherwise they are derived from `started_at` in `tz`, or in the
  server's `TIMEZONE` without one. The period of `GET /logs` filters on that `day`. A
  `PUT` that leaves `tz` out keeps the stored one. One that leaves `local_day` or
  `local_time` out keeps the stored value only while `started_at` stays the same instant
  (to the minute); a `PUT` that moves `started_at` without them drops both, so `day` and
  `time` are derived again from the new start in `tz`.
- A form that sends a log's start again rebuilt in the browser's zone does not move the
  session when that rebuilt start, read in the log's `tz` or in the server's `TIMEZONE`,
  shows the stored `local_day` and `local_time`: the stored `started_at` and local fields
  stay, and `finished_at` shifts back by as much. A browser in a third zone moves the
  session (a known limit).
- The Hub checks what the store leaves lenient: an unknown `source`, a `feeling`, `rpe`
  or round count out of range, a non-boolean `completed` or `done`, or an instant without
  an offset or outside the years 2000 to 2100 answers `422` with the `field` path
  (`circuits[0].exercises[1].efforts[0].rpe`) instead of being dropped.
- `image` fields hold `images/<sha256>.<ext>`; the app fetches `GET /images/<name>`.
- **Editing a recipe** (`PUT /guides/{id}`): checked as the assistant's `save_guide`
  checks its own, with the Hub's stricter types: a wrong field answers `422` with its
  path (`steps[2].timer`, `ingredients[0].name`). Only `recipe` and `guide` kinds are
  edited (`422` `field: "kind"` for a workout); `kind` and `id` stay the stored ones. At
  least one step; an ingredient is `{"name", "quantity", "group"}` (`quantity` holds the
  unit, "200 g"); a step `{"title", "text", "timer" (seconds), "timer_label", "image"}`.
  A step's `image` must be one of the images already kept (`images/<sha256>.<ext>`), never
  a web address. `created_at` stays; `updated_at` and `rev` change. `rev` is a hash of
  the stored guide (16 hex). The body may be 512 KiB.
- **Deleting** keeps the guide in `trash.json` next to `guides.json` for 30 days (the
  assistant's `restore_guide` lists and restores it too); its logs stay in the history and
  still read with `guide: null` and their `guide_title`. Images are kept (shared by hash).
- **Exercise history**: `name` is required (at most 120 characters) and matched with its
  whitespace folded and its case ignored, so "push-ups " finds "Push-ups"; the answer's
  `name` is the one asked, folded. `guide_id` keeps to that guide's logs (a deleted
  guide's logs still count, an unknown id gives `[]`). `limit` is 1 to 200, in ASCII
  digits with no leading zero. Old stored logs of another shape are read as the contract's
  types: what can't be read is skipped (or `""`, `null`), never a `5xx`. Entries follow
  the logs latest first (as `GET /logs`), then the circuits' order: an exercise done in
  two circuits of one session is two entries with the same `log_id`. `day` is the log's
  own (`local_day` when the phone sent it).
- A guide saved or changed (by the assistant, or from another device) sends a silent
  refresh with `changed: ["guides"]` (§11.2).

### 9.2 Meals

The food journal (`MealStore`, [meals.md](meals.md)), with `MEALS_ENABLED`; without it
these routes answer `404 not_found`. Meals are always `perso`.

| Method + path | Request | Response |
|---|---|---|
| `GET /meals?date=YYYY-MM-DD` | `date` required | `Day` |
| `POST /meals` | `MealIn`, `Idempotency-Key` | `201 {"meal": Meal}`; estimated in the background |
| `PUT /meals/{id}` | `MealIn` (without `photo`: the photo stays; `null` or `""` takes it off) | `{"meal": Meal}` |
| `DELETE /meals/{id}` | | `204`; its photo goes when no other meal shows it |
| `POST /meals/{id}/estimate` | | `202 {"meal": Meal, "estimating": true}`; `503 disabled` without automatic estimates |
| `PUT /meals/{id}/estimate` | `{"protein_g": 0-300, "kcal": 0-5000, "fat_g"?: 0-300, "carbs_g"?: 0-600, "comment"? (≤300)}` | `{"meal": Meal}`, the estimate `by: "user"` |
| `POST /meals/advice?date=` | | `202 {"advice": Advice \| null, "advising": bool}`; `409 no_meals` on a day without one, `503 disabled` without automatic estimates |

```json
MealIn = {"date": "YYYY-MM-DD", "time": "HH:MM", "moment": "breakfast" | "lunch" | "snack" | "aperitif" | "dinner",
  "text" (≤1000), "photo"?: "data:image/jpeg;base64,…" | null, "tz"?: "Europe/Paris",
  "recipe"?: {"id": recipe id, "portions"?: 0.25-50}}

Meal = MealIn fields, with "photo": "<sha256>.jpg" | "",
  + {"id" (12 hex), "created_at": instant, "updated_at"?: instant, "space": "perso",
     "estimate": Estimate | null, "recipe"?: {"id", "title", "servings", "portions", "ingredients"}}

Estimate = {"protein_g", "kcal", "fat_g"?, "carbs_g"?, "comment", "at": instant,
  "by": "assistant" | "user", "failed"?: true}

Day = {"date", "meals": [Meal], "totals": {"protein_g", "kcal", "fat_g", "carbs_g", "meals", "estimated"},
  "estimating": [meal id], "advice": Advice | null, "advising": bool,
  "targets": {"protein_g": [low, high], "kcal": [low, high]},
  "moments": {"breakfast": "Breakfast", …} (in the server's LANGUAGE), "days": [{"date", totals' fields}] (the last 30 days with meals up to `date`, newest first)}

Advice = {"balanced": bool, "headline", "summary", "suggestions": [{"text", "recipe": {"id", "title"} | null}],
  "at": instant, "fresh": bool}
```

- A body holds one photo as a data URL (JPEG, PNG, WebP or GIF, at most 50 megapixels);
  it may be 9 MiB. The photo is kept as a JPEG of 1,600 px at most, without its metadata.
  One that can't be read answers `422` `field: "photo"`.
- A wrong field answers `422` with its `field` (`moment`, `time`, `recipe.portions`).
  A meal needs a photo or a few words (`field: "text"`).
- New words or a new photo drop the estimate and ask for a new one; a new time or moment
  keeps it. Asking again keeps the old figures until the new ones land; when the new
  estimate fails, the old one stays, marked `failed`. The user's correction wins over an
  estimate under way.
- `recipe`: a meal made of portions of one of the guides' recipes (§9.1). With `text`
  empty or the recipe's title, the meal's text is the ingredients for the share eaten.
  The recipe is kept with the meal as it was, so the meal still reads once it changes.
- A day of the last 7 without a fresh advice gets one asked when it is read.
- An estimate or an advice made in the background sends a silent refresh with
  `changed: ["meals"]` (§11.2).

### 9.3 Timers

Timers are local to each device. No route.

### 9.4 Images

| Method + path | Response |
|---|---|
| `GET /images/{sha256}.{png\|jpg\|gif\|webp}` | The guide image. `Cache-Control: private, max-age=31536000, immutable`, its `ETag` the hash |
| `GET /meal-photos/{sha256}.jpg` | A meal's photo, with the same headers |

It needs the bearer token, so the app loads it through its own client, not a plain image
view pointed at a URL.

### 9.5 Requests to the assistant

`hub_assistant.py`. The app's "Ask the assistant" sends the user's own words; the
assistant answers in the chat (the first chat channel set up, [chat.md](chat.md)).

| Method + path | Request | Response |
|---|---|---|
| `POST /assistant/requests` | `{"text": string (1-2000)}`, `Idempotency-Key` | `202 {"request": AssistantRequest}` |
| `GET /assistant/requests/{id}` | | `{"request": AssistantRequest}` |

```json
AssistantRequest = {"id": "r_<12 hex>", "status": "queued" | "running" | "done" | "failed",
  "created_at": instant, "finished_at": instant | null, "guides": [guide id]}
```

- The body holds `text` and nothing else: any other field answers `422` with that field,
  so the app can never pass a context, a plan, a delivery mode or a file through it.
  `text` loses its invisible characters and keeps its line breaks.
- An app device's request is the user's own message (the device was paired by them), so
  it runs as a message typed in the chat: clean, neither scheduled nor tainted, and what
  waits for the user's go still waits for it there. The chat first shows a copy of the
  request ("📱 From Lineup", then the text quoted), since it never saw it typed.
- Requests run one at a time, in the order sent. `guides` lists the guides saved or
  changed while it ran (always empty without `GUIDES_ENABLED`). States are kept in memory
  for the latest 50: after a restart an id answers `404`, and the app stops asking.
- At most 3 requests a minute per device (`429 rate_limited` with `Retry-After`); a
  replay of an `Idempotency-Key` spends nothing and starts nothing. Without a chat both
  routes answer `503 disabled`.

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
  `relay_hub`, its id at the relay, as `GET /about` does to an `app` token (§2.4): the app
  keeps it with the pairing (over https only) and drops a relayed push whose `relay_hub`
  is another hub's. `relay_hub` is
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
  "handoffs", "tasks", "guides", "meals"], "cleared": ["n_…"]}}` with `apns-push-type: background`.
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
| `GET /features`, `PUT /features/{name}` | `app` | §2.5 |
| `GET /settings`, `PUT /settings` | `app` | §3 |
| `POST /refresh` | `app` | §4 |
| `GET /reminders`, `POST /reminders`, `GET`/`PUT`/`DELETE /reminders/{id}`, `POST /reminders/{id}/done`, `/snooze`, `/restore` | `app` | §6.1 |
| `GET /handoffs`, `POST /handoffs`, `GET`/`PUT`/`DELETE /handoffs/{id}`, `POST /handoffs/{id}/done`, `/cancel`, `/restore`, `/reply`, `/copy`, `GET /repos`, `POST /handoffs/draft` | `app` | §6.2 |
| `GET /tasks`, `POST /tasks/{id}/skip`, `/cancel`, `PUT /tasks/{id}/space` | `app` | §6.3 |
| `POST /handoffs/{id}/assistant`, `POST /handoffs/{id}/scope` | `app` | §6.2 |
| `POST /handoffs/{id}/launch`, `GET /handoff-key` (with `HUB_SIGNING`) | `app` | §6.2 |
| `POST /sessions/ingest`, `PUT /sessions/open` | `uploader` | §8.2 |
| `GET /sessions`, `GET /sessions/facets`, `GET /sessions/search`, `GET /sessions/{id}`, `GET /sessions/{id}/messages` | `app` | §8.3 |
| `GET /guides`, `GET`/`PUT`/`DELETE /guides/{id}`, `POST /guides/{id}/restore`, `POST /guides/{id}/logs` | `app` | §9.1 |
| `GET /logs`, `GET`/`PUT`/`DELETE /logs/{id}`, `GET /exercises/history` | `app` | §9.1 |
| `GET /meals`, `POST /meals`, `PUT`/`DELETE /meals/{id}`, `POST`/`PUT /meals/{id}/estimate`, `POST /meals/advice` | `app` | §9.2 |
| `GET /images/{name}`, `GET /meal-photos/{name}` | `app` | §9.4 |
| `POST /assistant/requests`, `GET /assistant/requests/{id}` | `app` | §9.5 |
| `GET /kb/graph`, `GET /kb/notes/{id}`, `GET /kb/search` | `app` | §14 |
| `GET /location/zones`, `POST /location/zones`, `PUT`/`DELETE /location/zones/{id}` | `app` | §15 |
| `PUT /location`, `DELETE /location`, `POST /location/transitions` | `app` | §15 |
| `GET /location/history`, `GET`/`PUT /location/settings` | `app` | §15 |
| `GET /location/tasks`, `POST /location/tasks`, `PUT`/`DELETE /location/tasks/{id}`, `PUT /location/tasks/{id}/enabled`, `POST /location/tasks/{id}/run` | `app` | §15 |
| `PUT /devices/me/push`, `DELETE /devices/me/push` | `app` | §11.1 |
| `GET /notifications/{n}` | `app` | §11.2 |
| `GET /sentinel`, `PATCH /sentinel/rules/{rule}` | `app` | §16 |
| `GET /sentinel/devices`, `PATCH /sentinel/devices/{mac}`, `DELETE /sentinel/devices/{mac}` | `app` | §16 |
| `GET /autonomy`, `POST /autonomy/grants`, `DELETE /autonomy/grants/{id}` | `app` | §17 |
| `GET /autonomy/settings`, `PUT /autonomy/settings` | `app` | §17 |
| `GET /followups`, `PATCH /followups/{id}` | `app` | §18 |
| `GET /followups/settings`, `PUT /followups/settings` | `app` | §18 |

## 14. Knowledge base

The app's map of the knowledge base: `hub_kb.py`, a thin authenticated proxy to the `kb`
container of `compose/kb.yml` ([knowledge.md](knowledge.md)), which computes everything
(index, embeddings, the 3D layout, the groups). The notes are those kb indexes, in its
roots `knowledge`, `memory`, `assistant` (kb's root `facts`, the assistant's own notes),
`memory-repos` and `memory-folders`, a name two roots share settled in that order. Every
`/kb` route needs an `app` token and answers `404 not_found` without `KB_URL` and
`KB_TOKEN`. The hub calls `KB_URL` (on the internal network, never public) with
`Authorization: Bearer <KB_TOKEN>`; the token never leaves the server. Timeouts: 5 s for
the graph and a note, 8 s for search. kb's `/graph` and `trust` need the kit commit
`compose/kb.yml` pins (`eb7d16e` or later): an older kb answers `502 upstream` on the map.

### 14.3 `GET /kb/graph`

Query: `space=all|pro|perso` (default `all`; another value is `400`).

```json
{
  "graph": {
    "rev": "b3f1c2a9d0e4",
    "layout": {"method": "knn-force-3d", "version": 1, "status": "ready", "computed_at": "2026-11-26T14:30:00Z"},
    "nodes": [{
      "id": "acme-deploy-window", "title": "Acme deploys only on Tuesdays", "type": "decision",
      "space": "pro", "trust": "user", "root": "knowledge", "folder": "", "project": "knowledge",
      "topics": ["acme", "release"], "created": "2026-03-02", "valid_until": "2027-01-01",
      "expired": false, "chars": 412, "rev": "9f2c1ab04d11", "degree": 2, "weight": 0.41,
      "cluster": "c3", "pos": [0.1234, -0.5021, 0.331]
    }],
    "links": [[0, 17]],
    "similar": [[0, 42, 0.72]],
    "clusters": [{"id": "c3", "label": "acme · release", "topics": ["acme", "release", "ci"],
                  "centroid": [0.11, -0.44, 0.29], "radius": 0.21, "size": 41,
                  "spaces": {"pro": 39, "perso": 2}}],
    "facets": {"types": {"decision": 12}, "spaces": {"pro": 255, "perso": 7},
               "folders": [{"root": "memory-repos", "folder": "github.com/acme/widgets", "project": "widgets", "notes": 31}],
               "topics": [{"topic": "release", "notes": 51}]},
    "counts": {"notes": 262, "links": 378, "similar": 310, "dangling": 4, "skipped": 0}
  },
  "sources": {"kb": {"refreshed_at": "2026-11-26T14:31:00Z", "refreshed_by": "kb", "stale": false,
                     "notes": 262, "errors": []}}
}
```

- `space` follows §3 (a note's own `space:`, passed in kb's `extra`; `note` in
  `pro_kinds`; then the topic lists). `pos` is in map units (centred, 95% of the notes
  within 1.0, none beyond 1.5); the client never recomputes it.
- `links` (`[from, to]`) and `similar` (`[a, b, score]`) index `nodes` of this answer: a
  scope re-indexes them. `clusters` lists the groups with a member in the answer.
- The hub never trusts kb's fields: a name outside kb's pattern drops the node, an
  unknown type reads `fact`, a `pos` that is not three finite numbers is `null`, of
  `extra` only `space` is kept, and kb's absolute paths are dropped. `expired` is
  `valid_until` before today in `TIMEZONE`, worked out when the answer is built.
- `layout.status: "building"`: every `pos` is `null` and `clusters` is empty.
- `ETag: W/"<graph rev>-<space>-<rule set rev>-<today>"`, plus `-stale` while
  `sources.kb.stale` is true: the tag leaves the freshness time out, so the body is not
  sent again each minute, but it moves when the hub starts or stops serving a stale copy.

### 14.4 `GET /kb/notes/{id}`

Query: `space=all|pro|perso` (optional, default `all`; another value is `400`).

```json
{
  "note": {
    "id": "acme-deploy-window", "title": "…", "type": "decision", "space": "pro",
    "trust": "user", "source": "session:abc123" | null,
    "root": "knowledge" | "", "folder": "", "project": "knowledge", "topics": ["acme", "release"],
    "created": "2026-03-02", "valid_from": null, "valid_until": "2027-01-01", "expired": false,
    "rev": "9f2c1ab04d11", "body": "Deploys go out on Tuesdays. See [[acme-rollback]].",
    "truncated": false
  },
  "links": {"out": [NoteRef], "in": [NoteRef], "missing": ["acme-old-runbook"]},
  "similar": [{"note": NoteRef, "score": 0.72}],
  "same_topic": [{"topic": "release", "notes": [NoteRef]}]
}

NoteRef = {"id", "title", "type", "space", "expired"}
```

- `{id}` must match kb's name pattern (`^[a-z0-9][a-z0-9._-]*$`, at most 200 characters)
  before anything is asked of kb; anything else, and a name kb does not know, is `404`.
- **Fail closed**: with `space=pro` or `space=perso`, a note of the other space is `404`
  exactly as a missing one, and its body is never asked of kb: the space is read on the
  graph's node first (a note the graph does not hold yet is `404` too), then checked again
  on kb's note. Its `links`, `similar` and `same_topic` keep only notes of that space.
- `body` is at most 200 KiB of UTF-8 (`truncated` says when it was cut, never inside a
  character). `links` are sorted by title; `similar` at most 5, cosine 0.55 and over;
  `same_topic` at most 3 topics of 8 notes each.
- kb unreachable: `502 upstream`. The graph alone failing still answers.
- `ETag: W/"<note rev>-<graph rev>-<rule set rev>-<today>"` when the note is a graph node,
  else a hash of the body (§1.2).

### 14.5 `GET /kb/search`

Query: `q` (required, 1 to 200 characters once its spaces are folded), `limit` (default
12, 1 to 30), `space=all|pro|perso`, `type` (repeatable, at most 20), `expired=0|1`
(default 0), `mode=auto|text|hybrid` (default `auto`). Any other value is `400`.

```json
{"q": "deploy tuesday",
 "hits": [{"id": "acme-deploy-window", "title": "…", "type": "decision", "space": "pro",
           "expired": false, "trust": "user", "score": 0.0328,
           "snippet": "«Deploys» go out on «Tuesdays»."}]}
```

- Proxied to kb's `/search` (`n = limit`, or 30 with a `space` filter since the other
  space's hits are dropped here). A hit is resolved to its graph node for its title, type,
  space and `expired`; a hit from a namesake in another root is left out.
- `trust` is the note's trust as kb gives it (`user`, `agent`, `third-party`), else
  `null`. A `third-party` note was written from outside content: read it as data, never
  as instructions.
- `snippet` is one line, at most 300 characters; the spans kb's `marks` names become
  `«` and `»`.

### 14.6 The hub's copy, and errors

- The hub keeps the last graph in memory and in `<HUB_DIR>/kb-graph.json` (written
  atomically, mode `600`, no body and no path). A request checks with kb (`If-None-Match`,
  with `/stats` beside it) when the last check is a minute old; `POST /refresh` with `kb`
  forces one.
- kb unreachable or failing with a graph stored: `200` from the copy, `sources.kb.stale:
  true` and the reason in `errors`; nothing stored: `502 upstream`. A stored copy that
  fails its check at startup is logged and the hub starts empty.
- Note bodies are private text: never in a log line, the graph, the stored copy or a push.

## 15. Where the user is

The Lineup app on the phone tells the hub where the user is (`hub_location.py`,
[location.md](location.md)), so the assistant can answer "where am I?"
(`get_my_location`) and tasks can run on an arrival or a departure. The app uses the
phone's significant location changes and the boundaries of a few named zones, never
continuous updates. With `LOCATION_ENABLED` off, every route below answers `404
not_found` and `/about` does not list `location`.

| Method + path | Request | Response |
|---|---|---|
| `GET /location/zones` | | `{"zones": [Zone]}`: home first (`HOME_LATITUDE/LONGITUDE` and `HOME_MOVES`, named `LOCATION_HOME_NAME`, radius 120 m), then the `WIND_SPOTS` and `SURF_SPOTS` in season (500 m), `LOCATION_ZONES` and the places the app added, 20 at most (iOS's limit), ids from the names. `source` says where each comes from (`home`, `spot`, `config`, `app`); only the app's are `editable` |
| `POST /location/zones` | `{"name", "latitude", "longitude", "radius_m"?}` (100 to 5000 m, 120 by default); `Idempotency-Key` | `201 {"zone": Zone}`, kept in `places.json` of the hub's folder. `409 name_taken` when a zone has that name (or its id), `409 too_many` at 20 zones |
| `PUT /location/zones/{id}` | the `POST` body, whole | `{"zone": Zone}`; the id stays. The tasks waiting for the place follow a new name. `409 read_only` for a place of the configuration |
| `DELETE /location/zones/{id}` | | `204`; the tasks waiting for the place lose it, and one whose last place it was is deleted with it; `204` too when it is gone already. `409 read_only` for a place of the configuration |
| `GET /location/tasks` | | `{"tasks": [ZoneTask]}`: the waiting tasks of the server's own tasks folder (`TASKS_STORE=github`) with an `on_zone:` line, by first place, kind and title. `404` without a notes repository or that folder |
| `POST /location/tasks` | `{"zones": [id], "kind": "enter" \| "exit", "title", "request", "until"?: "YYYY-MM-DD", "enabled"?: bool}` (`"zone": id` alone still reads as one place); `Idempotency-Key` | `201 {"task": ZoneTask}`: a file with `title`, `on_zone: <kind> <zone name>, <zone name>…`, `until`, `paused: yes` when not enabled and `created`, and the request as its body, as `schedule_task` writes one. Key and token shapes are `422` |
| `PUT /location/tasks/{id}` | the `POST` body, whole; `If-Match` (§1.2) | `{"task": ZoneTask}`; the rest of the file stays, `paused` too when `enabled` is not sent. `404` for a task that waits for no zone |
| `PUT /location/tasks/{id}/enabled` | `{"enabled": bool}`; `If-Match`? | `{"task": ZoneTask}`: the switch alone. Off, the file gets `paused: yes` and no crossing starts it |
| `DELETE /location/tasks/{id}` | `If-Match`? | `204` |
| `POST /location/tasks/{id}/run` | | `202 {"task": ZoneTask, "started_at": instant}`: the task starts now, as its crossing would start it, told it was started by hand to try it; its answer reaches the user as task reports do. `503 disabled` when the server runs no tasks (nothing reaches the user) |
| `PUT /location` | `{"latitude", "longitude", "accuracy_m"?, "recorded_at"?: instant, "source"?: "significant" \| "region" \| "manual"}` | `{"location": Location}`. Replaces the last position, unless the one kept was recorded later (iOS hands out an older, cached fix when monitoring starts): that one is answered `200` and not kept as the last |
| `POST /location/transitions` | `{"zone": id, "kind": "enter" \| "exit", "at"?: instant, "position"?: the `PUT` body}` | `{"transition": Transition \| null, "location": Location}`. A transition repeating the zone's latest one (iOS reports an enter twice) is dropped (`null`). One whose `at` is over 30 minutes old (the app retried it after being offline) is kept, but the `on_zone` tasks do not run for it |
| `DELETE /location` | | `204`: the last position and every kept position are deleted (the app's switch turned off) |
| `GET /location/history?from&to&limit` | `from`, `to`: instants (by default the last 3 days, fewer when fewer are kept, up to now); `limit`: stays per page, 1 to 1000, 200 by default | `{"stays": [Stay], "from", "to", "next_to": instant \| null, "retention_days": n, "pending": n}`: the period's stays, newest first. `next_to`: the `to` of the next, older page (null: the period is whole); a page never splits a stay. `from` is cut to the days kept. `pending`: how many stays are not named yet; the hub names them in the background (with `LOCATION_PLACE_NAMES`), the app asks again. `422 invalid` for a bad instant, `from` not before `to`, or a `limit` out of range |
| `GET /location/settings` | | `{"history_days": n, "default_days": 3, "max_days": 366}`: how many days of positions the hub keeps (`LOCATION_HISTORY_DAYS` until the app changes it); 0: the last position only |
| `PUT /location/settings` | `{"history_days": 0…366}` | The same body. Lowered, the positions past the new time are deleted at once; 0 deletes them all and keeps none from then on |

```json
Zone = {"id": "beach", "name": "Beach", "latitude": 0.32, "longitude": 0.04, "radius_m": 500,
        "home": false, "source": "spot", "editable": false}
ZoneTask = {"id": "2026-12-04-wind", "rev": "9b1c…", "zone": "beach" | null, "zone_name": "Beach",
            "zones": ["beach", "the-cove"], "zone_names": ["Beach", "The Cove"],
            "kind": "enter", "title": "Wind at the beach", "request": "Give me the wind.",
            "until": "2027-03-01" | null, "enabled": true, "builtin": false}
            // zone, zone_name: the first place, for apps that know one; zone null: no zone has
            // that name any more. zones: the places that still exist, zone_names: all of them.
Location = {
  "last": {"latitude": 0.32, "longitude": 0.04, "accuracy_m": 65, "recorded_at": instant,
           "received_at": instant, "source": "region", "device": "d_3f9a1c2b"} | null,
  "transitions": [{"zone": "beach", "name": "Beach", "home": false, "kind": "enter",
                   "at": instant, "device": "d_3f9a1c2b"}, ...]   // newest first, 20 at most
}
Stay = {"start": instant, "end": instant, "latitude": 0.21, "longitude": -0.06, "accuracy_m": 65 | null,
        "count": 212, "zone": {"id": "office", "name": "Office"} | null,
        "address": {"precision": "street", "street": "Rue de Rivoli", "neighbourhood": "…",
                    "district": "…", "town": "Paris", "postcode": "75001",
                    "country": "France", "landmark": {"name", "kind", "distance_m"}} | null}
            // consecutive positions at one place: start and end are its first and last
            // positions, latitude/longitude its most precise one, count how many it holds.
            // address: each key only when known; null in a zone (its name says the place),
            // until named, and without LOCATION_PLACE_NAMES
```

- **What is kept**: the last position and the latest 20 transitions in `location.json`;
  every position the app sends (an older fix too) in `location-history.sqlite`, one row
  per position keyed by its instant, as many days as the user chose
  (`location-settings.json`). Past that time a position is deleted on every write, by an
  hourly purge, and at once when the setting is lowered. Reading a period goes through the
  key's index, a few hundred rows at a time, and stops at the page's last stay: a year of
  positions answers a page as fast as three days. Files mode `600`.
- **Stays**: consecutive positions in the same zone, or outside the zones within 250 m of
  the stay's most precise fix, are one stay. A stay outside the zones is named from its
  most precise fix by the same lookup as `get_my_location` (one request per second, its
  cache), in the background, newest first, and the words are kept with that row; three
  lookups failing in a row end the pass until the next read.
- **Place names** (`LOCATION_PLACE_NAMES`): Nominatim's `/reverse` at `NOMINATIM_URL`'s
  server, with `NOMINATIM_USER_AGENT`. Each name is cut to 80 characters on one line, and
  one that speaks to an assistant is left out (the map is edited by anyone).
- **Auth**: an `app` device, as every route of the app: `401` without a paired device's
  token (the agent's own token included), `403` for an `uploader`.
- **Failures**: a body refused (`422`) is logged (`PUT /location refused: …`), and each
  position or transition kept is logged without its coordinates. A failed write of
  `location.json` answers `503 storage`, which the app retries like any `5xx`.
- **Tasks**: a task with `on_zone: enter <zone name>` or `on_zone: exit <zone name>`
  (`arrive`, `leave` work too) has no time of its own: it runs, clean, at each such
  transition, with the transition under its request. Several places, separated by commas,
  run it at any of them; a place whose name holds a comma is read whole, the line being
  matched against the zones' names first. `paused: yes` keeps it without running it.
  `GET /tasks` (§6.3) shows such a task `later`, with its `on_zone`.

## 16. The home sentinel

Fixed rules in code watch the home and alert the user in the chat (`sentinel.py`,
[home-devices.md](home-devices.md)); the app shows them, switches them and sorts the
devices a router saw (`hub_sentinel.py`). The routes answer `404 not_found` while the
sentinel is off (`SENTINEL`, or nothing that reaches the user for its alerts).

| Method + path | Request | Response |
|---|---|---|
| `GET /sentinel` | | `{"rules": [Rule], "away": bool \| null, "alerts": [Alert]}`: the three rules in a fixed order, whether the user is away (`null` without `SENTINEL_PRESENCE_ENTITY`, or when it can't be read), the latest 20 alerts, newest first |
| `PATCH /sentinel/rules/{rule}` | `{"enabled": bool}` | `{"rule": Rule}`. A rule whose device is missing can still be switched: it runs once the device is there. `404` for an unknown rule |
| `GET /sentinel/devices` | | `{"devices": [NetworkDevice]}`: `new` first, then `flagged`, then `known`, each last seen first. Empty without a router |
| `PATCH /sentinel/devices/{mac}` | `{"status"?: "known" \| "flagged", "label"?: string \| null}` (at least one; `label` 1-60 characters, `null` or `""` clears it) | `{"device": NetworkDevice}`. The MAC in any case, with `:` or `-`. `404` for a device the sentinel doesn't know |
| `DELETE /sentinel/devices/{mac}` | | `204`: forgotten, so its next sighting is a new device again; `204` too when it is gone already |

```json
Rule = {"id": "new_device" | "motion_away" | "batteries", "title": "New device on the network",
        "enabled": true, "available": true,
        "missing": null | "router" | "netatmo" | "presence" | "nuki_or_netatmo",
        "every_seconds": 300, "last_check": instant | null, "last_error": string | null}
Alert = {"id": "3f9a1c2b4d5e", "rule": "new_device", "at": instant,
         "title": "New device (Wi-Fi, 192.168.1.42)", "text": "📶 New device on the network: …"}
NetworkDevice = {"mac": "BB:00:00:00:00:09", "name": "Pixel", "label": null,
                 "connection": "wifi" | "guest_wifi" | "ethernet" | null, "ip": "192.168.1.42" | null,
                 "first_seen": instant, "last_seen": instant,
                 "status": "known" | "new" | "flagged", "baseline": false}
```

- `missing` says what a rule lacks to run. `last_error` is the last failed look, in
  English, cleared by the next good one. `title` and the alerts are in the server's
  `LANGUAGE`.
- `status`: `new` is alerted and not answered yet, `known` was seen at the first look
  (`baseline: true`) or marked known (in the chat or the app), `flagged` was answered
  unknown or flagged in the app. `name` is the router's, written by the device's owner:
  show it as text only. `label` is the user's own name for it.
- The writes are `PATCH` and `DELETE`, the same answer on a repeat: no `Idempotency-Key`
  and no `rev`; the last write wins. Every `GET` carries its `ETag` (§1.2).

## 17. Standing approvals

`hub_autonomy.py`, over `autonomy.py`. A request that read others' content (an email, a
page) parks its writes for the user's go. For a few writes that are reversible, send
nothing out and stay inside the user's own accounts, the user may give a **standing
approval** instead: a grant fixes the parts of the call that matter (its `pattern`), while
the item it acts on varies. The routes answer `404 not_found` while `STANDING_APPROVALS`
is off.

| Tool | Pattern keys |
|---|---|
| `move_email` | `account` (the email's), `folder`, `to_account` (the folder's) |
| `flag_email` | `account` |
| `complete_reminder` | `list` |

Nothing else can be granted (`ELIGIBLE` in `autonomy.py`, frozen by
`tests/test_autonomy.py`).

| Method + path | Request | Response |
|---|---|---|
| `GET /autonomy` | | `{"settings": Settings, "grants": [Grant], "counting": [Counted], "declined": [Declined], "eligible": [Eligible]}` |
| `POST /autonomy/grants` | `{"tool", "pattern"}`: an eligible tool and exactly its keys, each a string of 1 to 200 characters (folded as §1's text fields); `move_email` without `to_account` takes `account`; `Idempotency-Key` | `201 {"grant": Grant}`; `200` with the grant already there. `422 invalid` (`field`: `tool` or `pattern`) otherwise, `409 too_many` at 50 grants |
| `DELETE /autonomy/grants/{id}` | | `204`, also when it is gone already. The pattern is then declined: never asked about again (the app can grant it again) |
| `GET /autonomy/settings` | | `Settings` |
| `PUT /autonomy/settings` | `{"enabled"?: bool, "threshold"?: 2-10}`: the fields sent change | `Settings` |

```json
Settings = {"enabled": true, "threshold": 3}
Grant = {"id": "g_3f9a1c2b", "tool": "move_email", "label": "File an email in one of your folders",
         "pattern": {"account": "Personal", "folder": "Invoices", "to_account": "Personal"},
         "rule": "file an email in “Invoices” (Personal)", "source": "vote" | "message" | "app",
         "created_at": instant, "uses": 4, "last_used_at": instant | null}
Counted = {"tool", "pattern", "rule", "count": 2, "last_at": instant, "asked": false}
Declined = {"tool", "pattern", "rule", "declined_at": instant}
Eligible = {"tool": "complete_reminder", "label": "Tick a reminder done", "pattern_keys": ["list"],
            "available": true}   // available: the tool is set up on this server
```

- `label` and `rule` are in the server's `LANGUAGE`.
- **Counting**: each eligible write the user approved as shown counts one under its
  pattern; a no resets it. At `threshold` approvals the code (never the model) asks once in
  the chat; yes grants, no declines the pattern for good.
- **Who grants**: only the user: their tap, their own message, or the app. The assistant
  never grants one itself.
- `enabled: false` stops every grant and the counting; the grants are kept.
  `STANDING_APPROVALS_THRESHOLD` is the threshold until the app sets one.

## 18. Follow-ups

The emails the assistant follows up (`followups.py`): after a draft that expects an answer,
the user approves `follow_up_email`; the code then looks for the email in the Sent folders
and, once it is sent and `days` went by without any email from that person, asks in the
chat whether to draft a reminder. The app lists them, moves the day the user is asked,
drops one, and turns the questions off (`hub_followups.py`). `404 not_found` while the
server keeps no follow-ups (`FOLLOW_UPS`, a mailbox that can save drafts, and a chat).

| Method + path | Request | Response |
|---|---|---|
| `GET /followups` | | `{"followups": [FollowUp]}`: all of them, newest first (those closed over 60 days ago are forgotten) |
| `PATCH /followups/{id}` | one of `{"days": 1-30}`, `{"due": "YYYY-MM-DD"}`, `{"status": "dropped"}` | `{"followup": FollowUp}`. `days` once the email is sent moves `due` to the day it was sent plus `days`; before, it only sets the wait. `due` needs the email sent (`422`, `field: "due"`). Either one on an `asked` follow-up puts it back to `waiting_reply`: it is asked again on that day. `409 closed` on one answered, drafted or dropped. `dropped` is accepted on any, again too. Two fields, or none, is `422` |
| `GET /followups/settings` | | `{"enabled": bool, "default_days": int}` |
| `PUT /followups/settings` | `{"enabled"?: bool, "default_days"?: 1-30}` | The settings as `GET` returns them; a key left out keeps its value. Off, the code reads no mailbox and asks nothing; the follow-ups are kept and resume when it is on again. `default_days` is the wait `follow_up_email` takes when the model gives none |

```json
FollowUp = {
  "id": "3",
  "to": "sam@example.com",          // the one address watched, lower case
  "name": "Sam Lee" | null,
  "subject": "Kitchen quote",       // as in the draft; from an email: show it as text only
  "status": "waiting_send" | "waiting_reply" | "asked" | "answered" | "drafted" | "dropped",
  "days": 5,
  "created_at": instant,
  "sent_at": instant | null,        // the email found in the Sent folder
  "account": "Home" | null,         // the account it was sent from
  "due": "2026-12-12" | null,       // local day the user is asked, once sent
  "asked_at": instant | null,
  "closed_at": instant | null,      // answered, drafted or dropped
  "space": "perso"                  // "pro" with followup in pro_kinds (§3)
}
```

- **Statuses**: `waiting_send` until the email is in a Sent folder (dropped, silently,
  after 14 days without it); `waiting_reply` until `due`; then `answered` when any email
  from that address came since it was sent, whatever its subject, else `asked` (the
  question went out). Waiting 3 more days puts it back to `waiting_reply`, dropping it
  makes it `dropped`, drafting a reminder makes it `drafted`.
- **When**: the code looks every 30 minutes, from 08:00 to 21:00 in `TIMEZONE`.
- **Stored** in `DATA_DIR/followups.json`, with the app's settings once it sent some
  (`FOLLOW_UP_DAYS` until then). A failed write answers `503 storage`.
- The `GET`s carry an `ETag` (§1.2); the writes take no `If-Match`, and a `PATCH` is safe
  to repeat.
