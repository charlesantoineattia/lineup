# Contributing to Lineup

Thanks for helping. Bug reports, a run of a feature against a real service, docs, fixes and
new integrations are all welcome. A security issue goes through
[SECURITY.md](SECURITY.md), never a public issue.

## Before you start

- A bug or a small fix: open a pull request directly, or an issue first if you are unsure.
- A new feature or a change of behaviour: open an issue first, so we can agree on the shape
  before you write it.
- The [Not verified yet](README.md#not-verified-yet) list names what never ran against the
  real service. If you run one of those, an issue saying what worked and what didn't is a
  real contribution on its own.

## Development setup

Python 3.12 or later:

```bash
git clone https://github.com/robinalexandre/lineup.git && cd lineup
python3.12 -m venv .venv && . .venv/bin/activate
pip install -e ".[dev]"
python scripts/setup.py               # or: cp .env.example .env and edit it
```

Then start it with `uvicorn` as the README's [Development](README.md#development) section
shows. [AGENTS.md](AGENTS.md) is the guide to the code, for people and coding agents alike: the
layout, the conventions, the tool flags and the twelve steps of adding a feature, a model
provider or a chat channel. Read it before a change of any size.

## Checks

CI runs these on every pull request; run them before you push:

```bash
ruff check .
ruff format --check .        # `ruff format .` to fix
pytest -q                    # no network: HTTP through respx, the model through FakeLLM
```

When you touch them, also:

- `web/lineup/`: `npm ci && npm run typecheck && npm test && npm run build` there.
- `apple/`: `swift test --package-path apple/Packages/HubKit`, then the app builds as
  [apple/ARCHITECTURE.md](apple/ARCHITECTURE.md) says.
- `site/`: `python3 site/build.py --out site/public`; `tests/test_site.py` runs with pytest.

## Rules that matter here

- **Security first.** The rules that keep the agent safe are flags on each tool, enforced in
  `tools/base.py` ([AGENTS.md](AGENTS.md#tool-flags)). Never weaken one, or the entity
  policy for Home Assistant, without a test that shows why. A new tool that reads others'
  content taints; one that acts or writes waits after a read.
- **No personal data, ever.** Not in code, tests, fixtures, docs, screenshots or logs: no
  real names, addresses, phone numbers, emails, positions, IP addresses, hostnames, account
  ids or tokens, yours or anyone's. Test data is fictional (`Sam`, `example.com`,
  `192.0.2.x`, `0.0, 0.0` or famous public places). Before you attach a log or a
  screenshot to an issue, take out what is yours.
- **For anyone.** Nothing may assume one country, language, provider or habit: make it a
  setting and document it. Words the code says to the user go through `i18n.py` (English
  first, French kept up to date).
- **Say what was tested.** Each feature page has a "Verified" row: say what ran against the
  real service and what only against a fake.
- **English** for code, comments, commit messages and docs; the French pages of
  `docs/fr/` are the one exception (below).

## Translations

The pages someone who does not code reads (getting started, the apps, the features, privacy
in plain words) have a French twin in `docs/fr/<page>.md`, shown at
`lineup-agent.tech/fr/docs/<page>/`; the developer pages stay English. A twin starts with
front matter naming its English page and the hash of the English text it was translated from:

```markdown
---
source: docs/setup.md
source-sha256: 3f1c…
---
```

- **Changing an English page that has a twin** makes `tests/test_site_docs.py` fail and name
  the French page to bring in line. Translate what changed (`git log -p docs/<page>.md`
  shows it), or ask in the pull request for someone who reads French to do it, then run
  `python3 site/docsite.py translations --stamp <page>`. `python3 site/docsite.py
  translations` lists every twin and whether it is behind.
- **Writing a new twin:** natural French with "vous", the same headings as the English page
  one for one (the anchors are mapped by their order), code, setting names and commands
  untouched, and each link target copied as it is in English: `--stamp` rewrites the targets
  for `docs/fr/` (to the twin when there is one, at the matching heading) and records the
  hash. Then add nothing to `site/src/docs-nav.json`: its French label is already there.
- A new page in `docs/` needs a French label in `site/src/docs-nav.json` even when it has
  no twin: the French sidebar lists it under "Pour les techniciens (en anglais)".

## Pull requests

- One subject per pull request, small enough to review in one sitting. Branch names like
  `fix/calendar/all-day-events`; commit messages in
  [Conventional Commits](https://www.conventionalcommits.org/) form
  (`fix(calendar): keep all-day events in the user's time zone`).
- The description says what changed and why, how you tested it, and what you left out.
  The pull request template lists the rest.
- Every pull request needs green CI and an approving review from the maintainer, who may
  ask for changes; it is then squash-merged into `main`. Reviews happen in spare time:
  thanks for your patience.

## License

Lineup is under the [GNU AGPL v3](LICENSE). By opening a pull request you agree that your
contribution is licensed under the same license. There is no contributor agreement to sign.
