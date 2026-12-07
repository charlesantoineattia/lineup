# Dev activity

| | |
|---|---|
| **What it does** | Your pull requests, review requests, pipeline runs and followed issues in the Lineup app, with what each waits for: read, acknowledge, park, stop watching, track a review request; with `HUB_GITHUB_ACTIONS`, approve, merge and re-run on GitHub. Push notifications when a PR needs you, gets a comment, is ready to merge or ends, a review is asked of you, a run fails or an issue moves. |
| **What you need** | The hub for the Lineup app ([hub.md](hub.md)): `HUB_ENABLED=true` and `PUBLIC_URL`. A notes repository (`NOTES_REPO`, `GITHUB_TOKEN`) that the pr-watch skill of [claude-code-kit](https://github.com/robinalexandre/claude-code-kit) syncs its `pr-watch/` folder to from your computers. |
| **Settings** | `HUB_DEV=true`; `HUB_GITHUB_ACTIONS`, `HUB_GITHUB_POLL_SECONDS`, `HUB_GITHUB_RESYNC_SECONDS`, `HUB_WEBHOOK_SECRET`. Whether dev items are Pro is the rule set's kinds `pr`, `review`, `build`, `issue` (`HUB_PRO_KINDS`, or the app's settings). All of them: [settings.md](settings.md#dev-activity). |
| **Check it works** | `GET /hub/v1/about` lists `dev` in `features`. Open Lineup's dev pane: your tracked PRs show, and `sources.github.refreshed_by` reads `assistant` within three minutes of the start. |
| **Verified** | The test suite only, against fake GitHub answers and copies of the notes repository. Ported from a private deployment where it runs every day against GitHub and Azure DevOps. |

The hub reads pr-watch's files from its copy of the notes repository
([hub-api.md](hub-api.md#7-dev-activity-prs-review-requests-runs-issues)), applies
pr-watch's rules itself, and writes back the same files the pr-watch script writes, so
every computer sees what you did in the app at its next sync.

## What the server does by itself

- **GitHub sync.** Every `HUB_GITHUB_POLL_SECONDS` (180 by default; `0` turns it off), the
  server asks GitHub, with `GITHUB_TOKEN`, what a computer's `pr_watch.py check` would:
  every tracked GitHub PR, the new open PRs involving you, the review requests, the
  followed issues and the pipeline runs of your repositories. The records that changed are
  written in one commit per poll, as the computer `assistant`. Every request is
  conditional, and a rate limit is waited out before asking again.
- **Shared snapshot.** What the computers' PR panes fetched since their last `check` is in
  pr-watch's snapshot on the `pr-cache` branch; the server reads it at most once a minute,
  when the app asks.
- **Pushes.** A change of `pr-watch/` (a poll, a webhook, a computer's sync, a write from
  the app) is compared with the copy before it, and the news is pushed
  ([hub-api.md](hub-api.md#113-what-triggers-a-push)). An acknowledgement that ends with
  its day brings the PR back at midnight.

## Webhooks

Optional: they make the app follow GitHub within seconds instead of the poll's minutes.

1. Set `HUB_WEBHOOK_SECRET` to a long random string (`openssl rand -hex 32`) and restart.
2. In each repository (or organization) you want followed, add a webhook: payload URL
   `<PUBLIC_URL>/hub/v1/github/webhook`, content type `application/json`, the same
   secret. Pick the events `Pull requests`, `Pull request reviews`, `Pull request review
   comments`, `Issue comments`, `Issues`, `Check runs`, `Check suites`, `Statuses` and
   `Workflow runs`.
3. On the notes repository, add one with `Pushes` too: the hub then reads the files a
   computer's sync pushed at once, instead of at its next 10-minute read.

GitHub's `ping` answers `204` and a good delivery `202`. Every delivery's signature is
checked over the raw body; a bad one answers `401`, and an address that sends too many is
held back without delaying the deliveries that are signed right
([hub-api.md](hub-api.md#102-webhook)). A repository whose webhook spoke in the last day
is then read on each delivery, and by the poll only every `HUB_GITHUB_RESYNC_SECONDS`.
With the dev activity turned off in the app (Settings > Features), a signed delivery
answers `404` and is not read.

## Host actions

`HUB_GITHUB_ACTIONS=true` lets the app approve, merge, re-run a failed check and re-run a
pipeline run on GitHub, with `GITHUB_TOKEN`. Off by default: the token then reads and
writes only the notes repository's files. The token needs to be allowed those actions on
the repositories concerned (pull requests and Actions write access); GitHub's refusal
shows in the app as the host's own reason. A merge is refused unless the PR waits for
the merge, whatever the token could bypass, and names the commit it read so a push in
between makes GitHub refuse it.

## Azure DevOps

The pr-watch skill follows Azure DevOps PRs and pipelines too. The server never calls
Azure DevOps: it shows what the computers that reach it wrote, `POST /refresh` skips it
(`pc_only`), and its host actions answer `409`. Run pr-watch on a computer that reaches
your Azure DevOps to keep them current.

## What it may not do

- No host action without `HUB_GITHUB_ACTIONS`, and none ever on Azure DevOps.
- Third-party text (titles, comments, descriptions, logs) is data, kept to plain text and
  cut to its limit; what looks like a key or token is written `[redacted]` in the records
  and the step logs.
- A note, a reason or a reminder you type that looks like a key or token is refused, and
  nothing is written.
- A dev item is Perso until you make its kind Pro; a Pro item's push carries no text.
