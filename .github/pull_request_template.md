## What and why

<!-- What changed, and why, in a few lines. Link the issue it closes, if any. -->

## How it was tested

<!-- Tests added, and what ran against a real service (or only against a fake). -->

## Checklist

- [ ] `ruff check .`, `ruff format --check .` and `pytest -q` pass (and the web or Apple checks, if touched)
- [ ] No personal data anywhere: code, tests, fixtures, docs, screenshots (fictional test data only)
- [ ] No security rule weakened; a new tool has its flags (`taints`, `needs_clean_turn`...) and tests that a write parks after a read
- [ ] New settings in `config.py`, `.env.example` and `docs/settings.md`; new user-facing words in `i18n.py` (EN and FR)
- [ ] The feature's docs page says what was verified for real; the README's "Not verified yet" list is up to date
- [ ] I agree that this contribution is licensed under the AGPL-3.0
