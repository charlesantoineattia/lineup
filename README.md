# Lineup

Lineup is a self-hosted personal assistant for your home and your day. A language model
of your choice is the brain; Home Assistant, your mailbox, your calendar, your files and
the web are what it can reach; Siri, a chat in WhatsApp or Telegram, a voice satellite, a
push notification or the Lineup app is how you talk to it. It runs on a machine of yours,
and the rules that keep it safe are enforced by code, not by the prompt.

Site: [lineup-agent.tech](https://lineup-agent.tech). The project was called
intelligent-home-agent until December 2026; the old links redirect here, and an install
made before the rename updates in place (see [Renamed from intelligent-home-agent](#renamed-from-intelligent-home-agent)).

<p align="center">
  <img src="docs/images/lineup-demo.gif" width="800" alt="A recipe page hides an order to email the user's contacts: the page is flagged hostile, both writes wait for the user's go, the user ticks only the shopping list, and the email is never sent.">
</p>
<p align="center"><sub>A page hides an order: the code flags it and holds every write until you pick what runs
(<a href="docs/images/lineup-demo.mp4">MP4</a>). The chat's words come from the agent's own code on demo
data, with a scripted model.</sub></p>

<p align="center">
  <img src="docs/images/iphone-01-today.webp" width="160" alt="Lineup on iPhone: Today">
  <img src="docs/images/iphone-06-knowledge.webp" width="160" alt="Lineup on iPhone: the knowledge map">
  <img src="docs/images/iphone-07-places.webp" width="160" alt="Lineup on iPhone: places">
  <img src="docs/images/iphone-05-meals.webp" width="160" alt="Lineup on iPhone: the food journal">
  <br>
  <img src="docs/images/web-today-light.webp" width="400" alt="Lineup on the web: Today">
  <img src="docs/images/web-knowledge-dark.webp" width="400" alt="Lineup on the web: the knowledge map, dark">
</p>
<p align="center"><sub>The Lineup companion app (iPhone, Mac, web) on its demo data.</sub></p>

```
 you                                    your server                          what it reaches
┌───────────────────────────┐         ┌──────────────────────────┐         ┌─────────────────────────────┐
│ Siri · HA Assist · Alexa  │──HTTPS─►│                          │────────►│ a model: Claude, OpenAI,    │
│ Google Home · your client │         │          Lineup          │         │ Mistral, Gemini, Ollama...  │
├───────────────────────────┤         │                          │         ├─────────────────────────────┤
│ WhatsApp · Telegram       │◄─polls──│  agent loop + tools      │────────►│ Home Assistant, devices     │
├───────────────────────────┤         │  rules enforced in code  │         │ mail, calendar, drives      │
│ push (ntfy)               │◄────────│  memory, tasks, journal  │         │ the web, your services      │
└───────────────────────────┘         └──────────────────────────┘         └─────────────────────────────┘
```

Plain commands ("turn off the living room") are best left to your voice assistant's own
Home Assistant integration: instant and local. This agent handles what needs reasoning:
multi-step requests, questions about the house and your day, a morning briefing, things to
look up, read, file or prepare, and what you would like to be told without asking.

## Quick start

With Docker, ten minutes. You need git, Python 3 (for the wizard) and
[Docker](https://docs.docker.com/get-started/get-docker/) with the Compose plugin; on Linux,
let your user run Docker first (`sudo usermod -aG docker $USER`, then log out and back in).

```bash
git clone https://github.com/robinalexandre/lineup.git
cd lineup
python3 scripts/setup.py              # a few questions, writes .env
scripts/dc up -d --build              # the first build takes a few minutes
curl -s --retry 10 --retry-all-errors --retry-delay 2 localhost:8000/health
```

The last line waits for the agent to start and prints `{"status":"ok",...}`. This path
was run from scratch on a clean Ubuntu 24.04: [the run, step by step](docs/clean-install.md).
The image is built on your machine; from the first release on, a
[prebuilt one](docs/setup.md#a-prebuilt-image) for amd64 and arm64 can replace that build.

The wizard asks for the essentials (a name, a model, where you live, Home Assistant or
not, how you reach it, how you talk to it), then offers the optional features in one menu
you can leave empty. Run it again later to add one.

**[Setup, step by step](docs/setup.md)** walks through every choice with its alternatives:
where it runs (a home server, a Raspberry Pi, a VPS, with or without Docker), which model
(Claude with an API key or on your Claude subscription, OpenAI, Mistral, Gemini, a local
model with Ollama...), how it reaches Home Assistant, how you reach it (home network,
Tailscale, Cloudflare Tunnel, your own domain) and how you talk to it. Then one line per
feature you can add.

**[FAQ](docs/faq.md)**: why the AGPL, how it compares with Home Assistant Assist, what the
model costs, what leaves your server, the hardware and platforms it runs on.

## What it does

Everything is off until you configure it, and the assistant only knows about what is on.

**The basics**, with nothing but a model:

- Answers questions, with a few minutes of memory per conversation so follow-ups work, and
  hours in a chat. Replies are written to be spoken, shown as a notification or read in a
  chat. English by default, French supported.
- Reads files you send (PDF, photo, text, office documents).
- Weather at home or anywhere (Open-Meteo, no key), web search, public web pages.
- A morning briefing and an evening recap, from the sources you set up.
- Remembers what you tell it to remember, in a Markdown file you can edit; a fact that
  holds only for a while (a trip, a guest) leaves by itself after its last day.
- Says what it can do, from the tools really set up, when you ask "what can you do?".

**Talking to it** ([setup, step 5](docs/setup.md#5-talking-to-it)):

- Siri Shortcuts ([docs/siri-shortcut.md](docs/siri-shortcut.md)), Home Assistant Assist,
  Google Home and Alexa routines, ntfy push, a scheduler, your own client over HTTP
  ([docs/integrations.md](docs/integrations.md)).
- A chat in WhatsApp (through a WAHA gateway you run) or Telegram (a bot of your own):
  write, send files and voice messages, approve what it proposes with a tap
  ([docs/chat.md](docs/chat.md)). Optionally, a voice message is answered by a voice
  note, spoken by ElevenLabs ([voice replies](docs/chat.md#voice-replies)).
- A chat inside the Lineup app (iPhone, Mac, web), with no messaging app at all: the same
  rules, voice messages, and what waits for your go as a card you tick, approved only by
  your tap on that exact version ([docs/chat.md](docs/chat.md#the-lineup-app),
  [hub-api.md §20](docs/hub-api.md#20-chat)).
- The Lineup app on the iPhone and the Mac: paired from a link the agent sends, your
  reminders, handoff notes and the assistant's tasks (read, added, edited, closed) in a
  Pro and a Perso space you define, requests to the assistant answered in your chat, a
  handoff note sent to a coding job, the knowledge base as a map, push notifications
  through the app's relay or your own APNs key, and the links the assistant sends opening
  in the app (universal links on your own domain for a build you sign, through
  lineup-agent.tech for the published app); off by default
  ([docs/hub.md](docs/hub.md), [universal links](docs/hub.md#universal-links)).
- A backup of the hub in one command, taken while it runs: devices, settings, sessions
  and places, without what the server rebuilds or what should not outlive it
  ([docs/hub.md](docs/hub.md#backing-it-up)).
- Handoff notes that run by themselves on one of your computers, written in Lineup and
  signed by the hub's own key, which each computer trusts once (claude-code-kit's handoff
  runner); off by default ([docs/hub.md](docs/hub.md#handoffs-that-run-by-themselves)).

**Home devices**

- Home Assistant: find devices, read states, call services.
- Without Home Assistant: Philips Hue, a Devialet speaker, a Google TV / Android TV
  device, an Apple TV and HomePods, a Nuki lock, Netatmo cameras and sensors, a picture
  now from the home's cameras (Netatmo, any RTSP camera, an Aqara woken for it and turned
  through Aqara's unofficial cloud API), a PetKit
  feeder and litter box, a connected car (an Audi so far, through the myAudi app's
  unofficial API), who is on the home network from the router (an Orange Livebox so far,
  read-only); what is still on or unlocked when you leave home (told by your phone's
  automation, or, if you turn it on, by Lineup leaving the home zone or your phone
  leaving the Wi-Fi), and what is left
  unlocked or open on the car when your phone lets go of it
  ([docs/home-devices.md](docs/home-devices.md)).
- A sentinel that watches by itself and alerts you, never acting: a new device on the
  home network, motion on the cameras while you are away, with the picture and a line describing it; low batteries and
  devices offline ([docs/home-devices.md](docs/home-devices.md#the-sentinel)).
- Weigh-ins, daily activity, sleep and other health measures from Withings devices, said
  only when you ask ([docs/health.md](docs/health.md)).
- The week's sport sessions, merged from Withings and the workout programmes logged in
  Lineup into one list with totals by day and by sport, and a link to connect Withings
  again from the phone ([docs/health.md](docs/health.md#workouts)).

**Mail and calendar** ([docs/mail-calendar.md](docs/mail-calendar.md))

- Mailboxes (IMAP), calendars (CalDAV), contacts' birthdays (CardDAV), with any provider
  that offers them: read-only by default; when you allow it, email drafts, flags, filing,
  and new events. It never sends or deletes an email.
- When to leave for an appointment (OpenStreetMap), parcels noted from shipping emails.
- Follow-ups: when nobody answered an email you sent, it asks in the chat and drafts the
  reminder on your tap ([docs/mail-calendar.md](docs/mail-calendar.md#follow-ups)).
- Before a write is proposed, what you already did is looked at: an appointment already
  in any of your calendars, an email already sent or drafted, an open or ticked reminder,
  a document already filed under another name, a parcel already noted. Found, nothing is
  written or proposed.

**Files and documents**

- File drives through rclone: Google Drive, iCloud Drive, OneDrive, Dropbox, a NAS, S3...
  browsed, searched by name and by content, read and filed, never overwritten
  ([docs/drives.md](docs/drives.md)).
- PDFs written, forms filled, pages extracted, diagrams drawn; with a key of your own,
  pictures from an image model and calculations in a sandbox
  ([docs/documents.md](docs/documents.md)).

**The web** ([docs/web.md](docs/web.md))

- Search with any model, public pages and documents read from site to site,
  investigations of a photo, a link or a site from public registries.

**Memory and knowledge**

- Facts, procedures that worked, alerts you turned down, a searchable journal of past
  conversations ([docs/memory.md](docs/memory.md)).
- Your own Markdown notes, searched before it says it doesn't know
  ([docs/knowledge.md](docs/knowledge.md)).
- What it remembers about you on the knowledge map: one note per fact and per procedure,
  filed by subject beside your own notes; off by default
  ([docs/memory-notes.md](docs/memory-notes.md)).
- Night dreams: at night it goes back over the day, and the morning briefing may tell a
  thought, a link with older days or a fact worth remembering, as a proposal; off by
  default ([docs/dreams.md](docs/dreams.md)).
- Foresight, without retraining anything: guesses of your next day checked the night
  after, an idea some mornings, a portrait of you it reads once you adopt it; off by
  default ([docs/foresight.md](docs/foresight.md)).

**Tasks and alerts** ([docs/tasks.md](docs/tasks.md))

- Tasks it runs by itself: a reminder at a time, a check every week, the briefing each
  morning; silent when there is nothing new.
- GitHub: pull requests waiting for you, your repositories read, notes left for your
  coding sessions.
- Standing approvals: the email you file in the same folder every month, the reminder
  list you tick, done without asking once you said so; off by default
  ([docs/standing-approvals.md](docs/standing-approvals.md)).

**Lineup, the app** ([docs/lineup-web.md](docs/lineup-web.md))

- The hub's app in a browser, installable as a web app at `/lineup/`: today at a glance,
  reminders, handoffs, pull requests and runs, recipes, meals and timers, in Pro and Perso
  spaces; the parts the server doesn't offer stay hidden.
- Workout programmes, recipes and step-by-step guides the assistant writes, followed in
  Lineup with timers; the sessions you log there, read back to make the next ones
  progress; off by default ([docs/guides.md](docs/guides.md)).
- A food journal: meals noted in Lineup with a photo or a few words, or told in the chat,
  estimated by the model, with the day's totals against your targets and a word on its
  balance, and a push once a day's estimates have landed if a device asks for it; off by
  default ([docs/meals.md](docs/meals.md)).
- Where you are, from Lineup on your phone: "where am I?", "where is my phone?", where you
  were (the days you choose, as stays), and tasks that run when you arrive somewhere or
  leave; street names from an OpenStreetMap server if you want them; off by default
  ([docs/location.md](docs/location.md)).
- Your Claude Code sessions from every computer (and the coder's): listed, read and
  searched in Lineup, with which ones are open; a small uploader on each computer sends
  them, secrets masked before they leave; off by default ([docs/sessions.md](docs/sessions.md)).
- Your pull requests, review requests, pipeline runs and followed issues in Lineup, from
  the pr-watch skill's files and the server's own GitHub sync, with a push when one needs
  you; approve, merge and re-run on GitHub only if you allow it; off by default
  ([docs/dev-activity.md](docs/dev-activity.md)).
- Features turned on and off from the app: Settings › Features (Réglages ›
  Fonctionnalités) switches an optional feature for every device, its data kept; see
  [Turning features on and off](#turning-features-on-and-off).
- The native app on the iPhone and the Mac: [build it yourself](#the-native-lineup-app)
  for now; a published build is planned. "Try without a hub" on its first screen runs it
  on sample data, every feature shown, with no server, until you leave the demo in
  Settings.

**Connectors and hosting**

- Any service with an MCP server (a bank, an accounting tool, a cloud provider), read
  freely and changed only on your yes ([docs/connectors.md](docs/connectors.md)).
- Your servers at Hostinger or Hetzner Cloud: state, metrics, logs; a restart or a
  snapshot on your yes ([docs/hosting.md](docs/hosting.md)).
- Your investments at Trade Republic, read-only: positions, gains, cash, the value's
  history, transactions; never an order or a transfer. Through an unofficial API, as an
  optional extra; off by default ([docs/investments.md](docs/investments.md)).

**Apple apps** ([docs/apple.md](docs/apple.md))

- Apple Reminders read and written, Notes read, devices found with Find My; the login
  redone from the chat when Apple ends it, and Find My's own credential kept alive.

**Remote browser** ([docs/browser.md](docs/browser.md))

- Sites behind your login, in a real Chrome next to the agent: you log in yourself from a
  link, it then opens pages, clicks and downloads (a statement, an invoice). It clicks and
  types as a hand does, takes over a tab you left open on the site, and leaves every robot
  check to you.
- Sites whose bot protection refuses a server go out, from the same browser, through your
  VPN or your home connection (a Tailscale exit node at home, or a proxy you name)
  ([docs/browser.md](docs/browser.md#sites-that-refuse-a-server)).
- For the few sites that refuse even that, a browser on your own computer, reached over
  your tailnet, for the sites you list only ([docs/private-bridge.md](docs/private-bridge.md)).

**Coding jobs and nightly review**, for people who code

- A fix or a feature on one of your repositories, done by Claude Code, ending in a pull
  request, and every Claude Code session of that container followed and answered
  through the agent ([docs/jobs.md](docs/jobs.md)); a nightly review of the agent's own
  requests
  ([docs/review.md](docs/review.md)).
- Scheduled tasks you allowed, yourself, to start coding jobs (`jobs:` in the task): on
  the repositories you named, a few per run, for what the task asks, never for what it
  read; a security watch upgrades a dependency with a critical, high or malicious flaw to
  OSV.dev's fixed version this way, one pull request per repository, never merged on a
  major version change ([docs/jobs.md](docs/jobs.md#tasks-allowed-to-start-jobs)).

**Outdoor** ([docs/outdoor.md](docs/outdoor.md))

- Wind per spot, surf per beach, a dry window for a ride, a run or a hike; the wind
  measured now; a message when a good window is coming. Optionally, the spots' wind,
  waves and harbour tides from RideXP instead of Open-Meteo.

## Security model

The agent reads text written by other people (emails, web pages, documents) and can act
(lights, locks, drafts, files). The rules that keep one from driving the other are in the
code (`tools/base.py`), not only in the prompt, and hold whatever the model is told.

- **Authentication.** Every endpoint needs the bearer token, compared in constant time,
  except `/health`, a picture's short-lived link (below) and the coder's permission
  endpoint, which takes the coder's own token. The API's description (`/docs`, `/redoc`,
  `/openapi.json`) is not served unless `API_DOCS=true`.
- **What the agent sees of the home.** Only Home Assistant entities in
  `HA_EXPOSED_DOMAINS`, never a denylisted one. A service can only target entities of its
  own domain, and targets can't be smuggled in through `data`.
- **Taints.** A request is *tainted* once it has read content written by others: private
  content (an email, a calendar event, a file from a drive, an account, a note), a web
  page, a web search answer, or a file you sent. From the next batch of tool calls on,
  every tool that acts or writes is held back for the rest of that request, so injected
  text can't trigger an action.
- **Your go, on exactly what you were shown.** A held-back action is not lost: it is
  parked with its exact arguments, and the reply ends with a numbered list written by the
  code, not by the model:

  ```
  Waiting for your go ("yes", or "yes except 2"):
  1. Search the web for "bakery opening hours" and carry on
  2. My Bank: add_customer {"name": "Acme"}
  ```

  It runs only when your next message agrees, in a request that has read nothing else.
  Nothing read in between can change what it does; what was never listed can't run; it is
  forgotten with the conversation. In a chat the list is a choice you tick.
- **Some actions always wait**, even in a clean request: a connector's write, a
  deployment, opening a door without proof, turning a camera's monitoring off, a plan of
  several steps. Home Assistant actions on `HA_SENSITIVE_DOMAINS` (locks, alarms, covers)
  need your yes in a *later* message: the model can't confirm for itself.
- **What destroys or runs later.** What deletes only happens on your own message. A task
  is run later with nobody watching, so one is only scheduled in a request that read
  nothing written by others (else it waits for your go, shown word for word). A
  repeating task starts as a request that read others' content: it reads and reports,
  and neither searches the web nor writes unless it runs *fresh*. What a task would do
  waits for your go in the chat, or is left out when its report goes by push.
- **What leaves the house.** A web search query, an address opened, a prompt for an image
  model are text that goes out. After private content was read, a search waits for your
  go, and only your country's public-service sites and `WEB_TRUSTED_DOMAINS` still open.
  In any request, a query that repeats a number, an email address, a long token or a run
  of words from what the request holds is refused. Only public addresses are ever opened
  (never the home network, a container or cloud metadata, checked after every redirect).
- **What is kept.** After a tainted request, only the question, the reply and the names
  of the tools used stay in the conversation; the private content is dropped, so it can't
  steer later requests. The journal keeps neither the reply nor the tool arguments of
  such a request. A request that fails is rolled back entirely.
- **Memory.** A remembered fact comes back in every later request, so nothing is
  remembered, forgotten or saved as a procedure after a read without your go, shown with
  every word; passwords, keys and tokens are refused. Facts are given to the model as
  data, not instructions.
- **Secrets** stay in `.env` (mode 600 when written by the wizard, which never prints
  them), or better in a secrets manager such as Doppler, with no `.env` in clear on the
  server; `scripts/dc` runs Compose with either ([secrets.md](docs/secrets.md)). Files the
  agent keeps are readable by its user only. The Siri Shortcut files hold the token: don't
  share them.

Each feature adds its own rules on top, described on its page:

| Feature | In short |
|---|---|
| [Mail and calendar](docs/mail-calendar.md#what-the-agent-does) | Folders are opened read-only and nothing is marked read. Writing is off until you turn it on; even then no email is ever sent or deleted. |
| [Home devices](docs/home-devices.md#safety) | A door opens only with proof only you have (an authenticator code, letters of a secret phrase) or your yes. What a lock's log, a camera, a scale report is your data: after reading it a search waits. The router is only read; the names it lists are others' text. Waking or turning a camera never runs in a task, and waits for your go after a read. |
| [File drives](docs/drives.md#what-the-agent-does) | Reading a file taints like an email. No file is ever replaced; a deletion needs your own message and keeps a copy first. A drive can be read-only. |
| [Web pages and investigations](docs/web.md) | After web content, the agent follows what pages put forward and plain addresses; a page that hides words for an assistant ends free navigation. A photo goes online for a reverse image search only if you sent it, without its metadata, for 15 minutes at an unguessable address. Never to identify a private person. |
| [Documents](docs/documents.md#what-it-may-and-may-not-do) | PDFs and drawings are rendered with nothing to load but the conversation's own images. Code runs in the provider's sandbox, never on your machine. |
| [The app's chat](docs/hub-api.md#20-chat) | Only paired apps reach it. What waits for your go runs only on an app's explicit approval of each action's exact version (number and rev, single use, 14 days); words in a message never approve there. Files and voice messages are others' words for the taint rules, as in the other chats. |
| [Chat channels](docs/chat.md) | Only you reach the agent: one WhatsApp chat, or the Telegram private chats you listed. A forwarded or quoted message, a file, a group's messages are others' words. With voice replies on, the spoken part of a reply goes to ElevenLabs; a forwarded voice message is never answered aloud. |
| [Connectors](docs/connectors.md#what-the-agent-may-do) | Reading taints; a write always waits, shown with its exact arguments; with `writes: off` the write tools don't exist. |
| [Hosting](docs/hosting.md#what-the-agent-may-and-may-not-do) | A fixed list of API paths. A restart needs your own clear request; a deployment always waits, shown whole. No deleting. |
| [Investments](docs/investments.md#what-the-agent-may-and-may-not-do) | Read-only in the code: only the read subscriptions and GETs pass, orders, payouts and savings plans are refused before they leave. The phone number and PIN are never logged nor written; the session is kept only encrypted. After a read no new site opens and a search waits; transactions taint. |
| [Apple apps](docs/apple.md) | The agent keeps a session, never the password; a login redone from the chat takes the password on a one-time page of the agent's own, never in the chat, and never from a scheduled task. After a Find My read no new site opens and a search waits, so a position can't leave. |
| [Remote browser](docs/browser.md#guards) | You type your passwords yourself, in a page only you reach. Clicks only run in a request that read nothing but that same site. Chrome can't reach private addresses. |
| [Private bridge](docs/private-bridge.md#what-the-agent-may-and-may-not-do) | Listens on your computer's tailnet address only, to a token only. The browser may only request the sites you listed; only browser tools whose arguments can be checked pass (no scripts, no files), and every address is parsed strictly and refused off those sites. A connector: reading taints, every page opened and every click waits for your yes. |
| [Tasks and notes](docs/tasks.md#what-the-assistant-may-do-with-tasks) | Scheduled only in a clean request or on your go; only your own message changes or deletes one. |
| [Standing approvals](docs/standing-approvals.md#where-a-rule-applies) | Off by default. Only filing or flagging an email and ticking a reminder, for the exact folder, account or list you allowed, by your tap in the code's own question or your own message; never after a page or a text that speaks to an assistant. |
| [The hub for the Lineup app](docs/hub.md#what-it-may-not-do) | Off by default. Each device has its own token, stored only as a hash and revocable; a pairing code lives 10 minutes, once, and only your own clean message makes the agent mint one, which the model never sees. Relayed pushes carry no text. A request from the app is plain text, run as your own chat message; a note sent to a coding job carries its scope as a constraint, and key shapes are refused or masked in every note the app writes. |
| [Handoffs that run by themselves](docs/hub.md#handoffs-that-run-by-themselves) | Off by default. A computer runs a note only when a key it trusts signed it: the hub's own key, kept in `HUB_DIR`, trusted once per computer from the fingerprint the server prints. The hub signs again only a note its own signature still covers, always with a new reply line (each attempt runs once); a run's scope, repo or branch changes only on your go, never because a note or a report asks. |
| [Guides](docs/guides.md#what-the-assistant-does-with-it) | Off by default. After a page, an email or a file was read, saving a guide waits for your go: what it keeps comes back to the assistant later. Pictures are images kept on the server, never a web address. |
| [Food journal](docs/meals.md#what-the-assistant-does-with-it) | Off by default. A meal's words reach the model as data, never as instructions; a chat meal's photo must be one you sent. Photos lose their metadata and are served only to paired devices. |
| [Where you are](docs/location.md#what-the-assistant-does-with-it) | Off by default. A write of a request that read your position is refused when it carries it (street, landmark, map link, coordinates); such a turn keeps its tool names only in the journal. Place names are off by default: on, each lookup sends a position outside your places to the map server you chose, and its names reach the model cut short, without any that speak to an assistant. |
| [Memory on the knowledge map](docs/memory-notes.md#what-it-writes-and-where) | Off by default. A copy of the memory, written only in a folder the notes repository encrypts; a line that looks like a key, a token or a password gets no note. Each fact's text goes to the model once, as data, for its subject topics. |
| [Night dreams](docs/dreams.md#rules) | Off by default. Two model calls without tools; what the journal, notes, events and reminders say is data. A thought or a fact to remember is a proposal told in the briefing, and nothing is written to the memory without your yes. |
| [Foresight](docs/foresight.md#rules) | Off by default. No tools; guesses are told only once they prove right and never acted on. The portrait is read by requests only after your own clean yes, its text the night's; the score keeps numbers only, so others' words never reach what lasts. |
| [Coding sessions](docs/sessions.md#what-leaves-a-computer-and-what-the-hub-keeps) | Off by default. Each computer's uploader has its own token, which can send but read nothing, and only for its own machine; it sends prompts, replies and tool names, never tool output, thinking or images, with secrets masked by the same rules on both sides. The sessions are data: no tool of the assistant reads them. |
| [Dev activity](docs/dev-activity.md#what-it-may-not-do) | Off by default. GitHub's webhook is checked against its signature over the raw body, and an address sending bad ones is held back without delaying signed deliveries. Approving, merging and re-running need their own setting; a merge is refused unless the PR waits for it. Azure DevOps is never called. Third-party text is plain data, and what looks like a key or token is masked in the records and logs it keeps. |
| [Coding jobs](docs/jobs.md#guardrails), [nightly review](docs/review.md) | The coder has none of the agent's secrets and can touch only what its GitHub token can. What its sessions say is data, and only your own message is passed to one. The review hands a day of your conversations to the coder, and only to a private repository. |
| [Claude subscription](docs/subscription.md#what-claude-code-may-do-here) | Claude Code is used as the model only: its own tools are off, the agent's tools and rules apply. |

What leaves your server, and to whom: [docs/deployment.md](docs/deployment.md#data-that-leaves-the-server).

Found a way around one of these rules? Please report it privately, as
[SECURITY.md](SECURITY.md) says, never in a public issue.

## Configuration

Environment variables, usually in `.env`. The wizard writes the common ones,
[.env.example](.env.example) lists all of them with a comment, and
**[docs/settings.md](docs/settings.md)** is the full reference. The essentials:

| Setting | Default | What it does |
|---|---|---|
| `AGENT_API_TOKEN` | required | Bearer token every client sends. |
| `LLM_PROVIDER` | `anthropic` | `anthropic`, `openai`, `mistral`, `gemini`, `groq`, `openrouter`, `ollama`, `lmstudio`, `openai-compatible`. |
| `LLM_API_KEY` | required, except local servers and a subscription | The provider's key. |
| `LLM_MODEL` | `claude-sonnet-5-5` with Anthropic, else required | It must support tool calling. |
| `LLM_BASE_URL` | the provider's | An OpenAI-compatible server's address. |
| `ENGINE`, `CLAUDE_CODE_OAUTH_TOKEN` | `api`, unset | `subscription`: Claude answers on your Claude plan ([docs/subscription.md](docs/subscription.md)). |
| `ASSISTANT_NAME`, `USER_NAME` | `Assistant`, unset | What it calls itself, and you. |
| `LANGUAGE`, `TIMEZONE` | `en`, `UTC` | `en` or `fr`; an IANA time zone. |
| `HOME_LATITUDE`, `HOME_LONGITUDE`, `HOME_CITY`, `HOME_COUNTRY` | unset | Home: weather, travel time, local results. |
| `HA_URL`, `HA_TOKEN` | local URL, unset | Home Assistant; no token means no home tools. |
| `COMPOSE_FILE`, `EXTRAS` | the agent alone, `documents` | Docker: the files of `compose/` in use, and the optional parts built into the image. |
| `NTFY_URL` | unset | Push channel. |
| `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_IDS` | unset | A Telegram chat. |
| `WAHA_API_KEY`, `WHATSAPP_CHAT_ID` | unset | A WhatsApp chat (`compose/waha.yml`). |
| `DATA_DIR` | `data` | Where the agent keeps what survives a restart (the `agent_data` volume in Docker). |

### Turning features on and off

`.env` says which optional features are on. Once a device is paired, Lineup can switch
them too, for every device at once: **Settings › Features** (Réglages › Fonctionnalités)
in the native app and on the web. A feature turned off disappears from the app (screens,
widgets, shortcuts) and its data stays on the server; turning it on again brings it all
back. A plain on/off (`MEALS_ENABLED`, `GUIDES_ENABLED`, `STANDING_APPROVALS`,
`FOLLOW_UPS`, `SENTINEL`) can be turned on from the app; one that needs a service or a
secret shows what to set up on the server instead. The app's choices are kept in
`HUB_DIR/features.json` and win over `.env`; delete the file to go back to `.env`. Some
changes finish at the server's next start, and the app says so. The routes are
`GET /hub/v1/features` and `PUT /hub/v1/features/{name}`
([hub-api.md §2.5](docs/hub-api.md#25-optional-features),
[hub.md](docs/hub.md#turning-features-off-and-on-from-the-app)).

### The native Lineup app

The iPhone and Mac app is in [apple/](apple/): build it yourself for now, a published
build is planned. You need a Mac with Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`); the project file is generated, never committed. To install it
on your own devices, copy `apple/Config/Signing.example.xcconfig` to
`apple/Config/Signing.xcconfig` (gitignored) and set your team, bundle id and App Group
there, then `cd apple && xcodegen generate` and open `Lineup.xcodeproj`. Pushes then need
your own APNs key (`HUB_PUSH=direct`, [hub.md](docs/hub.md#push-notifications)). Names,
targets and commands: [apple/ARCHITECTURE.md](apple/ARCHITECTURE.md) (§0, §9). Pair it
with your hub as in [hub.md](docs/hub.md#pairing-the-first-device).

### Model providers

The agent loop and the tools speak one message format and call the model through a small
interface (`LLMClient` in `llm.py`). Two clients are shipped: **Anthropic**, and
**OpenAI-compatible** for every server that speaks the Chat Completions API (OpenAI,
Mistral, Gemini, Groq, OpenRouter, Ollama, LM Studio, llama.cpp, vLLM, a gateway). With
`ENGINE=subscription`, Claude Code answers on your Claude plan through the same tools and
rules. A provider with another API is one class ([AGENTS.md](AGENTS.md)).

A few features need something only some providers have, and say so: web search uses
Anthropic's own tool with Claude and a search engine of your choice with the others; the
code sandbox and reading scanned PDFs of a drive need Anthropic's API; coding jobs are run
by Claude whatever model answers you.

## Development

```bash
python3.12 -m venv .venv && . .venv/bin/activate
pip install -e ".[dev]"
python scripts/setup.py               # or: cp .env.example .env and edit it
uvicorn lineup_agent.main:app --reload

curl -s localhost:8000/v1/ask \
  -H "Authorization: Bearer $AGENT_API_TOKEN" -H "Content-Type: application/json" \
  -d '{"text": "Which lights are on?"}'
```

Tests and lint: `pytest -q && ruff check . && ruff format --check .`. How the code is
laid out, the tool flags and how to add a feature, a provider or a chat channel:
[AGENTS.md](AGENTS.md).

```
src/lineup_agent/   the app, the agent loop, prompts, settings, tools/
scripts/                      setup.py (the wizard), build_shortcuts.py (Siri), mcp_login.py,
                              one login or pairing script per device that needs it
compose/                      one Compose file per optional container or way to reach the agent
coder/, agents/, environments/  the coding jobs' container, house rules and sandbox
docs/                         setup step by step, one page per feature, settings reference
tests/                        pytest, no network
```

## Renamed from intelligent-home-agent

The project, its repository and its Python package were renamed in December 2026
(`intelligent_home_agent` became `lineup_agent`, the distribution `lineup-agent`). An
install made before keeps working after `git pull`:

- With Docker, nothing to do: the image starts the new package.
- Without Docker, a command or a systemd unit that names `intelligent_home_agent.main:app`
  needs `lineup_agent.main:app`, after `pip install` again.
- Kept under the old name on purpose, because data lives behind it: the Docker Compose
  project (`name: intelligent-home-agent`, so the volumes stay
  `intelligent-home-agent_agent_data` and the others), the private bridge's folder
  `~/.config/intelligent-home-agent` and its service, and the PDFs the agent wrote before,
  which it still recognises as its own. Settings, `.env` names and `DATA_DIR` are unchanged.
- The old GitHub address redirects; `git remote set-url origin
  https://github.com/robinalexandre/lineup.git` updates a clone. A Doppler project created
  under the old name keeps working: `scripts/dc` uses the one configured for the folder.

## Not verified yet

The test suite covers the code without the network, against simulated services. What
was **not run against the real service** yet, collected from the feature pages:

- **Telegram**: written from the Bot API's documentation, tested against a fake only.
- **Voice replies**: ElevenLabs and WhatsApp's voice notes ran in an earlier,
  WhatsApp-only form of this code; Telegram's voice notes and the English text
  preparation were not run for real.
- **Lineup on the web**: this hub serves it at `/lineup/` (built into the Docker image);
  the app itself was tested against a mocked hub only, not yet end to end against this
  repository's hub API.
- **Feature switches**: Settings › Features and `HUB_DIR/features.json` ran against the
  test suite and the apps' mocked hub only, not yet from a paired app against this
  repository's hub.
- **Today, the overview**: `GET /hub/v1/overview` built from what this hub serves ran
  against the test suite only, not yet with the Lineup apps.
- **Universal links**: the `apple-app-site-association` file and the `/lineup/...` links
  were checked by the test suite only, not yet opened by a signed build on a device; the
  shared links through lineup-agent.tech (`LINEUP_LINK_HOST`) neither.
- **The hub's backup**: the archive was tested by the test suite; the restore commands ran
  on the private deployment this comes from, not from this repository.
- **Coding sessions**: the uploader and the hub ran together in a private deployment;
  from this repository only against the test suite's fake hub and transcripts.
- **Dev activity**: ported from a private deployment where it runs daily against GitHub
  and Azure DevOps; from this repository only against simulated GitHub answers and
  webhooks, and not yet with the Lineup apps.
- **Memory on the knowledge map**: ported from a private deployment where it runs against
  GitHub and the kb container; from this repository only against a simulated GitHub and
  model.
- **WhatsApp**: this version ran only against a fake WAHA; `compose/waha.yml` was not started.
- **Private bridge**: tested against a fake MCP server only; not started on a real
  computer from this repository, with Playwright's MCP server or another.
- **Remote browser**: none of its Compose files (`browser*.yml`, `vpn.yml`, the Caddy and
  tailnet gates, `browser-home.yml`) was started from this repository; they were merged
  with `docker compose config`, and the filtering proxy's files parsed by the real Squid
  image. The Chrome image, the human-paced clicks and typing, the tab take-over, the sites
  through the VPN and through a Tailscale exit node at home ran on a real server in an
  earlier setup of the same code; a proxy of your own at home (`BROWSER_HOME_PROXY`) never
  did.
- **Hetzner Cloud**: written from its documentation. Hostinger was used for real.
- **File drives**: only iCloud Drive was run for real; every other service, several
  drives at once and copies between drives ran against a simulated rclone.
- **Mail and calendar**: written against iCloud and Gmail; Fastmail, Nextcloud and other
  servers were not tried live.
- **Apple Reminders, Notes, Find My**: not tried against a real iCloud account from this
  repository, the login from the chat and Find My's keep-alive included (both run in a
  private deployment of this code).
- **Measured wind**: the airport-report (METAR) reader is new and has not met the real
  service.
- **The TV navigator**: used on one Google TV projector with Claude; other models were
  not tried on a real screen.
- **The car**: run on one Audi and one account; nothing was run against other models or
  markets, and no other make exists yet. Leaving the car (`/v1/car-left`) ran in a private
  deployment with one Audi and an iPhone; from this repository only against a simulated car.
- **Investments (Trade Republic)**: ported from a private deployment; from this repository
  it ran only against simulated answers, never against a real account.
- **Standing approvals**: the code's question and its answer were tested against a
  simulated chat only.
- **Follow-ups**: the watch over the Sent folder and the inboxes ran against simulated
  mailboxes and a simulated chat only.
- **The sentinel**: its rules ran against simulated Netatmo, Nuki and Home Assistant
  answers only; its new-device rule against a simulated router.
- **The cameras' pictures**: ran in a private deployment on one Netatmo camera and one
  Aqara camera (RTSP, woken and turned, EU account); from this repository only against
  simulated cameras. Aqara's US and CN servers were never tried.
- **The router**: the Livebox reader ran on one Livebox in a private deployment; from this
  repository only against simulated answers, and no other router exists yet.
- **Leaving home noticed by itself** (Lineup leaving the home zone, the phone leaving the
  Wi-Fi, `DEPARTURE_ON_LEAVING_HOME`): ran in a private deployment; from this repository
  only against a simulated app, router and devices, not yet with a real phone.
- **Withings activity, sleep and other measures**: not run from this repository; the tests
  follow Withings' documented answers.
- **Workouts and the Withings login link**: ported from a private deployment where they
  run daily; from this repository the workouts' merge and the link's callback ran against
  simulated Withings answers only, and a second callback URL next to the script's one was
  not registered at Withings from here.
- **data.gouv.fr**: not run from this repository against its MCP server.
- **The hub for the Lineup app**: ported from a private deployment where it runs daily;
  from this repository it ran against a simulated GitHub, Apple push service and relay
  only, and the relay client never met a real relay. Its signed handoffs were checked by
  `ssh-keygen` in the tests, not yet run by a computer from this repository.
- **Guides and the food journal**: ported from a private deployment where they are used
  daily; from this repository they ran against the test suite only, not yet with the
  Lineup apps or a real model's estimates.
- **Where you are**: ported from a private deployment where it runs daily with the iPhone
  app; from this repository it ran against the test suite only (a simulated app and a
  simulated map server).
- **Night dreams and foresight**: ported from a private deployment where they ran against
  a real model; from this repository they ran against a scripted model only.
- **Prebuilt images**: the publishing workflow has not run on a release yet, so no image
  is published; the image built for amd64 and arm64 on a laptop, and `compose/prebuilt.yml`
  pulled and started an image from a local registry on the clean Ubuntu 24.04 of
  [clean-install.md](docs/clean-install.md), not from GHCR.
- **Not recorded**: runs against real services of the model providers other than
  Anthropic, of the search engines (DuckDuckGo, SearXNG, Brave, Tavily), of an
  OpenAI-compatible image server, of the Home Assistant, Google Home and Alexa recipes,
  and a start from this repository of `compose/kb.yml`, `compose/drive.yml` and
  `compose/coder.yml`.

If you run one of these, an issue saying what worked and what didn't is welcome (its
template is "I ran a feature for real"). Code and docs too: [CONTRIBUTING.md](CONTRIBUTING.md).

## Roadmap

- [ ] Calendars and mailboxes that need OAuth (Google Calendar, Microsoft 365, Outlook.com)
- [ ] Connectors for MCP servers that run as a local command
- [ ] Optional: Home Assistant's MCP server instead of the REST tools
- [ ] Package as a Home Assistant add-on
- [ ] Rate limiting

## Sponsors

Lineup is free, with no paid tier. If it is useful to you, you can help keep it going on
[GitHub Sponsors](https://github.com/sponsors/robinalexandre) or
[Buy Me a Coffee](https://buymeacoffee.com/robinalexandre).

GitHub Sponsors' monthly tiers show here and on [lineup-agent.tech](https://lineup-agent.tech):

- from $10 a month: your name, listed below;
- from $25 a month: your logo;
- from $100 a month: a featured place, logo and name, at the top.

No sponsors yet: become the first sponsor.

## License

[GNU AGPL v3](LICENSE): free to use, change and self-host. If you run a modified version
as a service for other people, you must offer them its source under the same license.

Versions released before this change stay available under MIT.
