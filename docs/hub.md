# The hub: the API of the Lineup app

| | |
|---|---|
| **What it does** | Serves the Lineup app (iPhone, Mac) under `PUBLIC_URL/hub/v1`: devices paired from a link the agent sends, your Pro/Perso rule set, the reminders and handoff notes of your notes repository, push notifications. |
| **What you need** | `PUBLIC_URL` (the agent reached over HTTPS, [setup.md](setup.md#4-reaching-the-agent)); a notes repository for the notes ([tasks.md](tasks.md#the-notes-repository)); for pushes, a relay's address or your own APNs key. |
| **Settings** | `HUB_ENABLED=true`, `HUB_PUSH`, and the rest of the block: [settings.md](settings.md#the-hub-for-the-lineup-app). |
| **Check it works** | Ask the agent "send me a link to pair the Lineup app"; open it on the iPhone. `curl <PUBLIC_URL>/hub/v1/devices/me` answers `401` (on, waiting for a token) rather than `404` (off). |
| **Verified** | The test suite only, against a simulated GitHub, a simulated Apple push service and a simulated relay. Ported from a private deployment where pairing, the notes and direct pushes run daily; the relay client was never run against a real relay. |

The hub is a part of the agent, not another container: the same process, the same
address, under `/hub/v1`. Its contract with the app is [hub-api.md](hub-api.md). With
`HUB_ENABLED=false` (the default) every `/hub/v1` route answers `404`.

## Pairing the first device

Each device holds its own token; the server keeps only its hash. A device pairs with a
code valid 10 minutes, once:

- **From the chat.** "Send me a link to pair the Lineup app": the agent's
  `send_hub_pairing_link` mints a code, and the code (not the model) writes the
  `hub://pair` link under the reply. The model never sees the link or the code, and the
  chat hides them from what it quotes back when you reply to that message. Only your
  own message can ask for one: never a scheduled task, never a request that read
  someone else's words. It needs `PUBLIC_URL`.
- **From a computer**, with the agent's API token:

  ```bash
  curl -X POST -H "Authorization: Bearer $AGENT_API_TOKEN" -H "Content-Type: application/json" \
    -d '{"kind": "app"}' https://agent.example.com/hub/v1/pairing-codes
  ```

  The answer's `pair_url` opens the app, or the app's pairing screen takes the code.

Later devices are paired from one already paired, in the app's list of devices, which also
shows which device paired which and revokes a device (and the ones it paired) at once.

Pairing attempts are limited to 5 codes a minute per address. Behind a reverse proxy
(Caddy, Traefik, `compose/caddy.yml`...), the agent sees the proxy's address unless
uvicorn trusts it: set `FORWARDED_ALLOW_IPS` to the proxy's address in `.env` (uvicorn
reads it; the agent logs a warning when a forwarded address is ignored). Otherwise every
caller shares one budget, which slows pairing down but weakens nothing.

## Pro and Perso

The app shows two spaces. The rule set is yours: by default only the reminders of the
group `work` are Pro and everything else is Perso, until you change it in the app's
settings or ahead of time in `.env`:

- `HUB_PRO_KINDS`: kinds always Pro, for instance `handoff,session` when your coding
  notes are work;
- `HUB_PRO_GROUPS`: reminder groups that are Pro (a reminder's `group:` line), for
  instance the name of a client;
- `HUB_KB_PRO_TOPICS`, `HUB_KB_PERSO_TOPICS`: topics that place the notes of a knowledge
  base.

A note's own `space: pro` or `space: perso` line always wins. Once the app changed a list,
it is kept in `HUB_DIR/settings.json` and the setting no longer applies to it.

## The notes

With `NOTES_REPO` and `GITHUB_TOKEN`, the hub keeps a copy of the repository's reminders
and handoffs folders (and of the tasks folders of the assistants listed in
`agents.json`), refreshed every 10 minutes and at once after the agent's own writes, so
the app never waits for GitHub. The app's pull to refresh reads it again.

The app also writes them, through the same token, in the formats the notes already use
([hub-api.md](hub-api.md#6-reminders-handoffs-assistant-tasks)): it adds, edits, snoozes,
closes, restores and deletes reminders; adds, edits, answers, closes, restores and deletes
handoff notes; skips, cancels and moves the assistant's tasks between Pro and Perso. Each
write is made against the file as GitHub has it then, so a change made on a computer
meanwhile is never overwritten: the app is shown the note as it is now. The token needs
write access to the repository (`NOTES_WRITE` is about the agent's own tools, not the
app's writes).

The hub holds no signing key. A handoff note that runs by itself on a computer is signed
there; the hub shows it, can close or delete it, and can add an answer once its run came
back (which drops the signature the answer broke, so the run starts again only once a
trusted computer signs it). It never writes a note that runs by itself, and the app's
"launch", "run again with other settings" and "copy for another repo" are not served.

## The knowledge base

With the `kb` container (`compose/kb.yml`, `KB_URL` and `KB_TOKEN`, [knowledge.md](knowledge.md))
the app shows the knowledge base as a 3D map, opens a note with its links and look-alikes,
and searches it ([hub-api.md](hub-api.md#14-knowledge-base)). The hub only relays: kb
computes the map, and the hub keeps its last copy in `HUB_DIR/kb-graph.json` so the map
still opens while kb is down. A computer that asks for one space never gets a note of the
other. The map needs the kb version `compose/kb.yml` pins; rebuild the `kb` service when
the pin moves (`docker compose build kb`).

## Handing things to the assistant

- **A request typed in the app** ("Ask the assistant") is answered in your chat, as if you
  had typed it there, under a copy of it ("📱 From Lineup"). It needs a chat channel
  ([chat.md](chat.md)); only text goes through, at most 3 requests a minute per device.
- **A handoff note sent to a coding job** starts a job on the note's repository, as
  `start_job` does in the chat ([jobs.md](jobs.md)); the note's `scope` is a constraint
  of the job (read, review, edit, push). What the job says comes back under the note, and
  your answer in the app goes to the job. It needs coding jobs on and a note that names
  an `owner/name` repo; a note with scope `ops` runs on a computer only.

## The agent's own switches

The app also shows and changes what the agent already runs, each only when it is on:
the standing approvals (`STANDING_APPROVALS`), the follow-ups (`FOLLOW_UPS`) and the home
sentinel (`SENTINEL`). Their switches set from the app (turned off, a threshold, the days
waited by default) are kept with each one's own file in `DATA_DIR` and win over the
settings. `GET /hub/v1/about` lists which of them this server serves, so the app shows
only those screens.

## Turning features off and on from the app

Settings > Features in the app lists every optional feature: the meals, the workouts and
recipes, the reminders, the knowledge base... Turning one off hides it everywhere in the
app (screens, cards, widgets, shortcuts) and on every device; its data stays, so turning
it on again brings it all back. A feature that is a plain on/off in `.env`
(`MEALS_ENABLED`, `GUIDES_ENABLED`, `STANDING_APPROVALS`, `FOLLOW_UPS`, `SENTINEL`) can
also be turned on from the app when nothing else is missing; one that needs a service or
a secret (`NOTES_REPO`, `KB_URL`, a chat, coding jobs, `HUB_PUSH`) shows what to set up
on the server instead (the setup wizard). The app's choices are kept in
`HUB_DIR/features.json` and win over `.env`, which stays the default; delete the file to
go back to `.env`. The same screen also switches what the assistant does with no screen
of its own (the night dreams, the car, the cameras, spoken replies, the remote browser...):
those changes apply at the server's next start. Some changes finish at the server's next start (the assistant's own
tools for the meals or the guides): the app says so
([hub-api.md](hub-api.md#25-optional-features)).

## Push notifications

`HUB_PUSH` picks how pushes leave:

- **`relay`**, for the published Lineup app. Its APNs key belongs to its publisher, so
  pushes go through the publisher's relay, at `HUB_PUSH_RELAY_URL`. The address is given
  with the app (its settings screen and its store page say where); none is set by
  default and no relay is run by this project. The hub registers once and keeps the
  relay's secret in `HUB_DIR/push-relay.json`. The relay only ever gets a device token,
  a generic text ("Something new for you"), a badge count and an opaque reference; the
  app fetches the real text from your hub (`GET /hub/v1/notifications/{n}`), so the
  relay never sees a title, a body or an item.
- **`direct`**, when you build and sign Lineup yourself: your own APNs key. In the Apple
  developer account, Keys › + › Apple Push Notifications service; download the `.p8`
  once. Set `HUB_APNS_KEY` (`base64 -i AuthKey_XXXX.p8 | tr -d '\n'`), `HUB_APNS_KEY_ID`
  (the key's id), `HUB_APNS_TEAM_ID` (your team id) and `HUB_APNS_BUNDLE_ID` (your build's
  bundle id). Pushes then carry their text, except a Pro item's, whose text the app
  fetches from the hub (unless the device hides work titles), and unless a device turned
  "hide titles" on.
- **`off`** (default): no pushes; the app refreshes when it opens.

What pushes: a new handoff from another machine, a run note waiting for you, failed or
done, and a reminder at its time ([hub-api.md](hub-api.md#113-what-triggers-a-push)). Each
device picks its categories and whether its icon counts everything, Pro only or nothing.

## What it keeps

Everything is under `HUB_DIR` (`DATA_DIR/hub` by default), a folder the agent makes
readable by its own user only: `hub.sqlite` (devices and token hashes, push
registrations, the last 7 days of notification texts, idempotency keys), `settings.json`,
`features.json` (the features turned off or on in the app), `cache.json` (the copy of the notes repository, decrypted when it is encrypted),
`kb-graph.json` (the last map of the knowledge base, no note's text in it) and
`push-relay.json`. Back it up with `DATA_DIR`; losing it unpairs every device.

## What it may not do

- No route acts on the home, reads mail or talks to the model: the hub serves the app.
- A token of kind `uploader` reads nothing.
- The agent's own API token mints pairing codes and nothing else here.
