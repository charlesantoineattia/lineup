# Investments

| | |
|---|---|
| **What it does** | Reads your investments at a broker, read-only: positions, unrealized gains, cash, the value's history and gain over a period, transactions. Never an order, a payout or any change. Trade Republic is the first broker. |
| **What you need** | A Trade Republic account and its app on your phone (each login is confirmed there), and the `investments` extra: [pytr](https://github.com/pytr-org/pytr), which speaks to Trade Republic's private web API. |
| **Settings** | `TRADE_REPUBLIC_PHONE`, `TRADE_REPUBLIC_PIN`, `TRADE_REPUBLIC_SESSION_KEY`, `TRADE_REPUBLIC_WAF`; `EXTRAS` with `investments`; the wizard's `investments` item. |
| **Check it works** | `get_trade_republic_portfolio` is in the startup log's tools; ask "connect Trade Republic", confirm in the app, then "how are my investments doing?". |
| **Verified** | Ported from a private deployment. From this repository it ran only against simulated answers (a fake pytr client), never against a real account; the read-only guard was tested on pytr's real client, offline. |

"How are my investments doing?", "how much did I make this month?", "what did I buy
lately?": with a Trade Republic login, the agent reads your account and answers with a
few rounded figures and the trend.

```bash
EXTRAS=documents,investments          # without Docker: pip install ".[investments]"
TRADE_REPUBLIC_PHONE=+4915100000000   # the login's phone number, international
TRADE_REPUBLIC_PIN=0000               # its 4-digit PIN
TRADE_REPUBLIC_SESSION_KEY=...        # optional, below
```

Phone and PIN empty (the default): no tool, and nothing in the prompt. With them set but
the extra missing, the startup log says which extra to install and the feature stays off.
`scripts/setup.py` asks for them when you pick `investments` in its menu.

## An unofficial API

**Trade Republic publishes no API for this.** pytr, a community project, speaks to the
one Trade Republic's web app uses. That means:

- it is unofficial and unsupported: Trade Republic can change it at any update, and the
  tools then fail until pytr follows. The extra pins one pytr release for that reason;
- using it may not be allowed by the terms of your account: read them, and leave the
  feature off if in doubt;
- your phone number and PIN are sent to Trade Republic's login (and only there). They are
  never logged, never written to disk, never shown in an error.

## Connecting

1. Set `TRADE_REPUBLIC_PHONE` and `TRADE_REPUBLIC_PIN` in `.env` on the server, never in
   a repository.
2. Optionally set `TRADE_REPUBLIC_SESSION_KEY` to keep the session across restarts,
   encrypted in `DATA_DIR/trade-republic.session` (mode 600). The wizard makes one; by
   hand:
   `python3 -c "import base64, secrets; print(base64.urlsafe_b64encode(secrets.token_bytes(32)).decode())"`.
   Without it the session lives in memory only, and each restart needs a new login.
3. Restart, then ask the agent to connect Trade Republic: confirm the request in the
   Trade Republic app on your phone (or give it the authenticator code if your account
   uses one). The agent waits a little for your confirmation, then goes on with what you
   asked.

The web session is renewed every few minutes on its own. When Trade Republic stops
renewing it, or the login was not confirmed in time, the tools answer that the login must
be redone and the agent says so in one sentence. A task running by itself never starts a
login: only you, at your phone, can confirm one.

If the login answers HTTP 405 (Trade Republic's firewall), set `TRADE_REPUBLIC_WAF=awswaf`:
pytr then solves the firewall's challenge itself (a browser fingerprint and a proof of
work, sent to AWS's challenge service only).

## The tools

| Tool | What it gives |
|---|---|
| `get_trade_republic_portfolio` | Each position (name, ISIN, quantity, average buy price, current price, value, unrealized gain in euros and percent), the totals, the cash, the total in euros. |
| `get_trade_republic_portfolio_history` | Over `1d`, `5d`, `1m`, `6m`, `1y` or `max`: Trade Republic's own gain for the period (as its app's chart shows it), the value's start, end, highest, lowest and a few points. |
| `get_trade_republic_transactions` | Buys, sells, savings plans, dividends, interest, deposits, withdrawals and card payments, newest first: 90 days and 50 lines by default, 200 at most. |
| `trade_republic_login` | Starts the login (confirmed in the app), or finishes it with an authenticator code. |

Amounts are in euros, as Trade Republic keeps its accounts.

## What the agent may and may not do

- **Read-only, enforced in the code, not trusted to pytr.** pytr's client can also place
  orders, pay out cash and change savings plans. `tools/trade_republic.py` wraps it so
  that only the read subscriptions it needs (portfolio, cash, instruments, prices,
  transactions) are sent, only GETs to Trade Republic's own API pass over HTTP (plus the
  two login calls), and pytr's payout and cost calls are replaced by a refusal. An order,
  a payout, a savings plan, a price alarm or a watchlist change is refused before
  anything leaves, whatever the model asks.
- **Your account is your data.** After any of these reads, the request opens no new site
  of its own choosing and a web search waits for your go, so a figure can't leave in a
  query or an address.
- **Transactions are others' words.** A card payment or a transfer carries names and
  labels written by others: reading the transactions taints the request, and any write
  after it waits for your go.
- **Secrets.** The phone number and PIN stay in `.env`; pytr's own logger is silenced (it
  logs the firewall token and raw answers in debug). Only the session's cookies are kept,
  and only encrypted with your key.

## Another broker

Trade Republic is the first. Another broker is a module beside `tools/trade_republic.py`:
its own settings block in `config.py` (off by default), read-only tools of the same shape
with the same flags (`taints` on what carries others' words, `ctx.account_read` on every
read), a domain in `tools/capabilities.py`, and a section on this page. An unofficial
library goes in an optional extra.
