"""The user's investments at Trade Republic, read-only: portfolio, positions, cash, gains, the
value's history and the transactions, through pytr (the ``investments`` extra, pinned in
pyproject.toml) and Trade Republic's private web API (docs/investments.md).

Trade Republic publishes no API: pytr speaks to the one its web app uses. It is unofficial
and may break at any update, and Trade Republic's terms may not allow it.

Read-only is enforced here, not trusted to pytr: its client can also place orders, pay out
cash or change savings plans, so every WebSocket subscription goes through an allow-list of
read types and every HTTP call other than a GET through an allow-list of login paths. Every
read marks the request, so it then opens no new site of its own choosing
(ToolContext.account_read); the transactions also taint it (others' names and labels).

The phone number and PIN only ever go to Trade Republic's login: they are never logged
(pytr's own logger is silenced, it logs the WAF token and raw answers in debug) and never
written to disk. What is kept across restarts is the session's cookies, encrypted with
TRADE_REPUBLIC_SESSION_KEY; without that key the session lives in memory only.

The login is confirmed in the Trade Republic app (or with an authenticator code); the web
session it gives is refreshed every few minutes, and once Trade Republic refuses the
refresh, the tools say the login must be redone instead of failing quietly.

Trade Republic is the first broker. Another one is a module beside this one, with its own
settings block in config.py, read-only tools of the same shape and the same flags.
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
import re
import time
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from decimal import ROUND_HALF_UP, Decimal, InvalidOperation
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit
from zoneinfo import ZoneInfo

from intelligent_home_agent.tools.base import Tool, ToolContext, ToolError

log = logging.getLogger(__name__)

API_HOST = "api.traderepublic.com"
SESSION_URL = f"https://{API_HOST}/api/v1/auth/web/session"
# The web app's portfolio chart; the old portfolioAggregateHistory topic is gone.
CHART_URL = f"https://{API_HOST}/api-gateway/portfolio-chart/v2/chart"
# Trade Republic's web session lasts about five minutes; it is renewed this long before.
SESSION_SECONDS = 290
REFRESH_BEFORE_SECONDS = 30
ANSWER_TIMEOUT_SECONDS = 10.0
# How long the login tool waits for the user's confirmation in the app before answering:
# most confirm within seconds, and the request they asked before the login goes on in the
# same turn instead of their asking it again.
APP_WAIT_SECONDS = 45.0

# The only WebSocket subscriptions the client may send: reads of the account and of
# instruments. Orders, savings plans, price alarms, watchlist changes and the rest are
# refused before anything leaves.
READ_SUBSCRIPTIONS = frozenset(
    {
        "compactPortfolioByType",
        "cash",
        "instrument",
        "ticker",
        "timelineTransactions",
    }
)
# The only HTTP calls other than a GET: the login and its authenticator step.
LOGIN_POSTS = (
    re.compile(r"/api/v2/auth/web/login"),
    re.compile(r"/api/v2/auth/web/login/processes/[\w-]+/authenticator-verification"),
)
# pytr's calls that bypass its session (payouts, cost reports): never reachable here.
REFUSED_METHODS = ("payout", "confirm_payout", "order_cost", "savings_plan_cost")

# The chart's ranges that answer; 1w, 3m and 3y get HTTP 400.
TIMEFRAMES = ("1d", "5d", "1m", "6m", "1y", "max")
MAX_HISTORY_POINTS = 24
MAX_TRANSACTIONS = 200
MAX_TRANSACTION_PAGES = 20

RELOGIN = (
    "The Trade Republic connection must be redone: tell the user so in one sentence, and "
    "that asking you to connect Trade Republic starts it (they then confirm the login in "
    "the Trade Republic app)."
)


class ReadOnlyViolation(ToolError):
    """A call that would change the account, refused before it leaves."""


class LoginNeeded(ToolError):
    """No valid session: the user must log in again."""

    def __init__(self, reason: str = "") -> None:
        super().__init__(f"{reason} {RELOGIN}".strip())


def _silent_logger() -> logging.Logger:
    """pytr logs the WAF token, the login answer and every message received in debug, and
    raw error answers as errors: none of it goes anywhere."""
    quiet = logging.getLogger(f"{__name__}.pytr")
    quiet.handlers[:] = [logging.NullHandler()]
    quiet.propagate = False
    quiet.disabled = True
    return quiet


def guard(api: Any) -> Any:
    """Make a pytr client read-only and quiet, whatever it is asked."""
    api.log = _silent_logger()
    subscribe = api.subscribe

    async def read_only_subscribe(payload: dict[str, Any]) -> str:
        kind = payload.get("type") if isinstance(payload, dict) else None
        if kind not in READ_SUBSCRIPTIONS:
            raise ReadOnlyViolation(f"Trade Republic is read-only here: {kind!r} is refused.")
        return await subscribe(payload)

    api.subscribe = read_only_subscribe

    session = api._websession
    request = session.request

    def read_only_request(method: str, url: str, *args: Any, **kwargs: Any) -> Any:
        parts = urlsplit(url)
        if parts.hostname != API_HOST:
            raise ReadOnlyViolation("Trade Republic's session only goes to its own API.")
        if method.upper() != "GET" and not any(p.fullmatch(parts.path) for p in LOGIN_POSTS):
            raise ReadOnlyViolation(f"Trade Republic is read-only here: {method} is refused.")
        return request(method, url, *args, **kwargs)

    session.request = read_only_request

    def refused(*_args: Any, **_kwargs: Any) -> Any:
        raise ReadOnlyViolation("Trade Republic is read-only here.")

    for name in REFUSED_METHODS:
        setattr(api, name, refused)
    return api


class SessionStore:
    """The session's cookies, encrypted on the data volume; in memory only without a key."""

    def __init__(self, path: Path, key: str | None) -> None:
        self._path = path
        self._fernet: Any = None
        if key:
            from cryptography.fernet import Fernet

            try:
                self._fernet = Fernet(key.encode())
            except ValueError as exc:
                raise ValueError(
                    "TRADE_REPUBLIC_SESSION_KEY is not a Fernet key (44 base64 characters)."
                ) from exc

    @property
    def persistent(self) -> bool:
        return self._fernet is not None

    def load(self) -> list[dict[str, Any]] | None:
        if not self._fernet or not self._path.exists():
            return None
        from cryptography.fernet import InvalidToken

        try:
            cookies = json.loads(self._fernet.decrypt(self._path.read_bytes()))
        except (InvalidToken, ValueError):
            # Another key, or a damaged file: a new login replaces it.
            self.clear()
            return None
        return cookies if isinstance(cookies, list) else None

    def save(self, cookies: list[dict[str, Any]]) -> None:
        if not self._fernet:
            return
        self._path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self._path.with_suffix(".tmp")
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(self._fernet.encrypt(json.dumps(cookies).encode()))
        tmp.replace(self._path)

    def clear(self) -> None:
        self._path.unlink(missing_ok=True)


def _cookies_of(api: Any) -> list[dict[str, Any]]:
    return [
        {
            "name": c.name,
            "value": c.value,
            "domain": c.domain,
            "path": c.path,
            "expires": c.expires,
            "secure": c.secure,
        }
        for c in api._websession.cookies
        if c.domain.endswith("traderepublic.com")
    ]


def _restore_cookies(api: Any, cookies: list[dict[str, Any]]) -> None:
    for c in cookies:
        api._websession.cookies.set(
            c["name"],
            c["value"],
            domain=c.get("domain"),
            path=c.get("path") or "/",
            expires=c.get("expires"),
            secure=bool(c.get("secure")),
        )


def _login_failure(exc: BaseException) -> str:
    """Why the login failed, in words that hold neither the phone number, nor the PIN, nor
    Trade Republic's raw answer."""
    from pytr.api import LOGIN_ERRORS

    status = getattr(getattr(exc, "response", None), "status_code", None)
    if status is not None:
        if status == 405:
            return (
                "Trade Republic's firewall (AWS WAF) blocked the login: set "
                "TRADE_REPUBLIC_WAF=awswaf on the server and try again."
            )
        if status in (401, 403):
            return "Trade Republic refused the phone number or the PIN."
        if status == 429:
            return LOGIN_ERRORS["TOO_MANY_REQUESTS"]
        return f"Trade Republic refused the login (HTTP {status})."
    if isinstance(exc, TimeoutError):
        return "The login was not confirmed in the Trade Republic app in time."
    if isinstance(exc, ValueError) and str(exc) in LOGIN_ERRORS.values():
        return str(exc)
    if isinstance(exc, ValueError) and "AWS" in str(exc):
        return (
            "Trade Republic's firewall (AWS WAF) blocked the login: set "
            "TRADE_REPUBLIC_WAF=awswaf on the server and try again."
        )
    return f"The Trade Republic login failed ({type(exc).__name__})."


def _is_auth_error(error: Any) -> bool:
    text = json.dumps(error) if not isinstance(error, str) else error
    return any(word in text.upper() for word in ("AUTHENTICATION", "UNAUTHORIZED", "SESSION"))


def _decimal(value: Any) -> Decimal | None:
    if value is None:
        return None
    try:
        return Decimal(str(value))
    except InvalidOperation:
        return None


def _money(value: Decimal) -> float:
    return float(value.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP))


def _percent(gain: Decimal, cost: Decimal) -> float | None:
    if cost <= 0:
        return None
    return float((gain / cost * 100).quantize(Decimal("0.1"), rounding=ROUND_HALF_UP))


@dataclass
class _Login:
    """A login waiting for the user: confirmed in the app, or with an authenticator code."""

    api: Any
    needs_code: bool
    started: float
    task: asyncio.Task[None] | None = None


class TradeRepublic:
    def __init__(
        self,
        phone: str,
        pin: str,
        store: SessionStore,
        *,
        language: str = "en",
        waf: str = "off",
        client_factory: Callable[[], Any] | None = None,
        clock: Callable[[], float] = time.time,
    ) -> None:
        self._phone = phone
        self._pin = pin
        self._store = store
        self._language = language
        self._waf = waf
        self._factory = client_factory or self._pytr_client
        self._clock = clock
        self._api: Any = None
        self._expires_at = 0.0
        self._sec_acc_no: str | None = None
        self._login: _Login | None = None
        self._last_failure = ""
        self._lock = asyncio.Lock()

    def _pytr_client(self) -> Any:
        from pytr.api import TradeRepublicApi

        return TradeRepublicApi(
            phone_no=self._phone,
            pin=self._pin,
            locale=self._language,
            save_cookies=False,
            # pytr names its cookie file after the phone number; nothing is written there.
            cookies_file=os.devnull,
            use_v2_login=True,
            waf_token="awswaf" if self._waf == "awswaf" else None,
        )

    def _new_client(self) -> Any:
        return guard(self._factory())

    # --- Login ---------------------------------------------------------------------------

    @property
    def login_pending(self) -> bool:
        login = self._login
        if login is None:
            return False
        return login.needs_code or (login.task is not None and not login.task.done())

    async def login(self, code: str | None = None) -> dict[str, Any]:
        """Start the login, or finish it with the authenticator code it asked for."""
        login = self._login
        if code:
            if login is None or not login.needs_code:
                raise ToolError("No Trade Republic login is waiting for a code: start one first.")
            try:
                await asyncio.to_thread(login.api.complete_weblogin, code.strip())
            except Exception as exc:
                raise ToolError(_login_failure(exc)) from None
            await self._connected(login.api)
            return {"status": "connected"}
        if self.login_pending and login is not None:
            if login.needs_code:
                return self._code_needed()
            return {"status": "waiting_for_app", "note": "Already sent: confirm it in the app."}
        if await self._session_alive():
            return {"status": "connected", "note": "Already connected to Trade Republic."}
        api = self._new_client()
        try:
            seconds = await asyncio.to_thread(api.initiate_weblogin)
        except Exception as exc:
            raise ToolError(_login_failure(exc)) from None
        self._last_failure = ""
        if api.weblogin_needs_authenticator:
            self._login = _Login(api, needs_code=True, started=self._clock())
            return self._code_needed()
        self._login = _Login(api, needs_code=False, started=self._clock())
        task = self._login.task = asyncio.create_task(self._await_app(self._login))
        await asyncio.wait({task}, timeout=APP_WAIT_SECONDS)
        if task.done() and self._api is api:
            return {
                "status": "connected",
                "note": (
                    "The user confirmed in the Trade Republic app: go on at once with what "
                    "they asked before the login, without asking them to ask again."
                ),
            }
        if task.done():
            raise ToolError(self._last_failure or "The Trade Republic login did not complete.")
        return {
            "status": "waiting_for_app",
            "seconds": int(seconds),
            "note": (
                "Trade Republic sent a login request to the user's phone: tell them to confirm "
                f"it in the Trade Republic app within {int(seconds)} seconds. When they say it "
                "is done, go on with what they asked before the login, without asking them "
                "to ask it again."
            ),
        }

    def _code_needed(self) -> dict[str, Any]:
        return {
            "status": "code_needed",
            "note": (
                "This account confirms logins with an authenticator app: ask the user for "
                "the code it shows now, then call trade_republic_login again with it."
            ),
        }

    async def _await_app(self, login: _Login) -> None:
        try:
            await asyncio.to_thread(login.api.complete_weblogin)
        except Exception as exc:
            self._last_failure = _login_failure(exc)
            log.info("Trade Republic login not completed: %s", self._last_failure)
        else:
            await self._connected(login.api)
        finally:
            if self._login is login:
                self._login = None

    async def _connected(self, api: Any) -> None:
        async with self._lock:
            await self._drop_client()
            self._api = api
            self._login = None
            self._sec_acc_no = None
            self._expires_at = self._clock() + SESSION_SECONDS
            api._session_expires_at = self._expires_at
            self._store.save(_cookies_of(api))
        log.info("Trade Republic connected")

    async def _session_alive(self) -> bool:
        async with self._lock:
            try:
                await self._ready()
            except LoginNeeded:
                return False
        return True

    # --- Session -------------------------------------------------------------------------

    async def _ready(self) -> None:
        """A client with a fresh session, or LoginNeeded. Called with the lock held."""
        if self._api is None:
            cookies = self._store.load()
            if not cookies:
                reason = self._last_failure or "Not connected to Trade Republic."
                if self.login_pending:
                    reason = "A Trade Republic login is waiting for the user's confirmation."
                raise LoginNeeded(reason)
            api = self._new_client()
            _restore_cookies(api, cookies)
            self._api = api
            self._expires_at = 0.0
        if self._clock() >= self._expires_at - REFRESH_BEFORE_SECONDS:
            await self._refresh()

    async def _refresh(self) -> None:
        api = self._api
        try:
            resp = await asyncio.to_thread(api._websession.get, SESSION_URL, timeout=15)
        except Exception as exc:
            raise ToolError(f"Trade Republic unavailable ({type(exc).__name__}).") from None
        if resp.status_code in (401, 403):
            await self._expire()
            raise LoginNeeded("The Trade Republic session expired.")
        if resp.status_code >= 400:
            raise ToolError(f"Trade Republic unavailable (HTTP {resp.status_code}).")
        self._expires_at = self._clock() + SESSION_SECONDS
        api._session_expires_at = self._expires_at
        self._store.save(_cookies_of(api))
        # The WebSocket was opened with the previous session cookie.
        await self._close_socket()

    async def _expire(self) -> None:
        await self._drop_client()
        self._store.clear()
        log.info("Trade Republic session expired: a new login is needed")

    async def _drop_client(self) -> None:
        await self._close_socket()
        self._api = None
        self._expires_at = 0.0
        self._sec_acc_no = None

    async def _close_socket(self) -> None:
        if self._api is not None:
            try:
                await self._api.close()
            except Exception:  # noqa: S110 - a socket already gone is closed enough
                pass

    async def _account_number(self) -> str:
        """The securities account the portfolio subscription needs. Called with the lock."""
        if self._sec_acc_no is None:
            api = self._api
            try:
                data = await asyncio.to_thread(api.settings)
            except Exception as exc:
                status = getattr(getattr(exc, "response", None), "status_code", None)
                if status in (401, 403):
                    await self._expire()
                    raise LoginNeeded("The Trade Republic session expired.") from None
                raise ToolError(f"Trade Republic unavailable ({type(exc).__name__}).") from None
            number = data.get("securitiesAccountNumber") if isinstance(data, dict) else None
            if not number:
                raise ToolError("Trade Republic did not give the securities account.")
            self._sec_acc_no = str(number)
        return self._sec_acc_no

    async def _read(self, payloads: list[dict[str, Any]], *, retried: bool = False) -> list[Any]:
        """The answers to several subscriptions sent together, in their order; an answer
        Trade Republic refused is None. Called with the lock held."""
        from pytr.api import TradeRepublicError

        api = self._api
        ids: list[str] = []
        answers: dict[str, Any] = {}
        try:
            for payload in payloads:
                ids.append(await api.subscribe(payload))
            pending = set(ids)
            deadline = asyncio.get_running_loop().time() + ANSWER_TIMEOUT_SECONDS
            while pending:
                left = deadline - asyncio.get_running_loop().time()
                if left <= 0:
                    break
                try:
                    sub_id, _, answer = await asyncio.wait_for(api.recv(), left)
                except TradeRepublicError as exc:
                    if _is_auth_error(exc.error):
                        await self._expire()
                        raise LoginNeeded("The Trade Republic session expired.") from None
                    pending.discard(exc.subscription_id)
                    answers[exc.subscription_id] = None
                    continue
                except TimeoutError:
                    break
                if sub_id in pending:
                    pending.discard(sub_id)
                    answers[sub_id] = answer
                    await api.unsubscribe(sub_id)
            for sub_id in pending:
                await api.unsubscribe(sub_id)
        except ToolError:
            raise
        except Exception as exc:
            # A dropped or refused socket: open it again once, as the web app does.
            await self._close_socket()
            if retried:
                status = getattr(getattr(exc, "response", None), "status_code", None)
                if status in (401, 403):
                    await self._expire()
                    raise LoginNeeded("The Trade Republic session expired.") from None
                raise ToolError(f"Trade Republic unavailable ({type(exc).__name__}).") from None
            return await self._read(payloads, retried=True)
        if ids and all(i not in answers for i in ids):
            raise ToolError("Trade Republic did not answer in time.")
        return [answers.get(i) for i in ids]

    async def _fetch(self, payloads: list[dict[str, Any]]) -> list[Any]:
        async with self._lock:
            await self._ready()
            return await self._read(payloads)

    # --- Reads ---------------------------------------------------------------------------

    async def portfolio(self) -> dict[str, Any]:
        async with self._lock:
            await self._ready()
            number = await self._account_number()
            compact, cash = await self._read(
                [{"type": "compactPortfolioByType", "secAccNo": number}, {"type": "cash"}]
            )
            if compact is None:
                raise ToolError("Trade Republic did not give the portfolio.")
            raw = [
                p
                for category in compact.get("categories") or []
                for p in category.get("positions") or []
            ]
            isins = [p.get("isin") or p.get("instrumentId") for p in raw]
            instruments = await self._read([{"type": "instrument", "id": i} for i in isins])
            exchanges = [((inst or {}).get("exchangeIds") or ["LSX"])[0] for inst in instruments]
            tickers = await self._read(
                [
                    {"type": "ticker", "id": f"{isin}.{exchange}"}
                    for isin, exchange in zip(isins, exchanges, strict=True)
                ]
            )
        return portfolio_summary(raw, isins, instruments, tickers, cash)

    async def history(self, timeframe: str) -> dict[str, Any]:
        if timeframe not in TIMEFRAMES:
            raise ToolError(f"timeframe is one of {', '.join(TIMEFRAMES)}.")
        async with self._lock:
            await self._ready()
            number = await self._account_number()
            # Trade Republic accounts are kept in euros.
            params = {"secAccNo": number, "range": timeframe, "currency": "EUR"}
            try:
                resp = await asyncio.to_thread(
                    self._api._websession.get, CHART_URL, params=params, timeout=15
                )
            except Exception as exc:
                raise ToolError(f"Trade Republic unavailable ({type(exc).__name__}).") from None
            if resp.status_code in (401, 403):
                await self._expire()
                raise LoginNeeded("The Trade Republic session expired.")
            try:
                if resp.status_code >= 400:
                    raise ValueError
                answer = resp.json()
            except ValueError:
                status = resp.status_code
                raise ToolError(
                    f"Trade Republic did not give the portfolio's history (HTTP {status})."
                ) from None
        return history_summary(answer if isinstance(answer, dict) else {}, timeframe)

    async def transactions(self, since: datetime, limit: int) -> list[dict[str, Any]]:
        items: list[dict[str, Any]] = []
        after = None
        for _ in range(MAX_TRANSACTION_PAGES):
            (page,) = await self._fetch([{"type": "timelineTransactions", "after": after}])
            if page is None:
                raise ToolError("Trade Republic did not give the transactions.")
            for item in page.get("items") or []:
                at = _timestamp(item.get("timestamp"))
                if at is not None and at < since:
                    return items
                items.append(item)
                if len(items) >= limit:
                    return items
            after = (page.get("cursors") or {}).get("after")
            if not after:
                break
        return items


def _timestamp(value: Any) -> datetime | None:
    if not isinstance(value, str):
        return None
    try:
        at = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return at if at.tzinfo else at.replace(tzinfo=UTC)


def portfolio_summary(
    raw: list[dict[str, Any]],
    isins: list[str],
    instruments: list[Any],
    tickers: list[Any],
    cash: Any,
) -> dict[str, Any]:
    """Each position's value and unrealized gain, then the totals, largest first."""
    positions: list[dict[str, Any]] = []
    unpriced: list[str] = []
    total_value = total_cost = Decimal(0)
    for pos, isin, inst, ticker in zip(raw, isins, instruments, tickers, strict=True):
        inst = inst or {}
        name = inst.get("shortName") or inst.get("name") or isin
        quantity = _decimal(pos.get("netSize")) or Decimal(0)
        buy_price = _decimal(pos.get("averageBuyIn")) or Decimal(0)
        price = _decimal(((ticker or {}).get("last") or {}).get("price"))
        if price is None:
            unpriced.append(name)
            continue
        if inst.get("typeId") == "bond":
            # Bonds are quoted in percent of their face value.
            price /= 100
        value = price * quantity
        cost = buy_price * quantity
        gain = value - cost
        total_value += value
        total_cost += cost
        positions.append(
            {
                "name": name,
                "isin": isin,
                "quantity": float(quantity),
                "average_buy_price": float(buy_price),
                "price": float(price),
                "value": _money(value),
                "cost": _money(cost),
                "unrealized_gain": _money(gain),
                "unrealized_gain_percent": _percent(gain, cost),
            }
        )
    positions.sort(key=lambda p: p["value"], reverse=True)
    accounts = [
        {"amount": _money(_decimal(a.get("amount")) or Decimal(0)), "currency": a.get("currencyId")}
        for a in (cash if isinstance(cash, list) else [])
    ]
    gain = total_value - total_cost
    summary: dict[str, Any] = {
        "positions": positions,
        "invested_value": _money(total_value),
        "invested_cost": _money(total_cost),
        "unrealized_gain": _money(gain),
        "unrealized_gain_percent": _percent(gain, total_cost),
        "cash": accounts,
        "priced_at": datetime.now(UTC).isoformat(timespec="minutes"),
    }
    eur_cash = sum(
        (Decimal(str(a["amount"])) for a in accounts if a["currency"] == "EUR"), Decimal(0)
    )
    summary["total_eur"] = _money(total_value + eur_cash)
    if unpriced:
        summary["unpriced"] = unpriced
        summary["note"] = "No price now for the unpriced positions: they are left out."
    return summary


def history_summary(answer: dict[str, Any], timeframe: str) -> dict[str, Any]:
    found = []
    for p in answer.get("points") or []:
        if not isinstance(p, dict) or not isinstance(p.get("timestamp"), int | float):
            continue
        value = _decimal(p.get("netValue"))
        if value is not None:
            found.append((int(p["timestamp"]), value, p.get("performance") or {}))
    found.sort(key=lambda point: point[0])
    if not found:
        return {"timeframe": timeframe, "points": [], "note": "No value over this period."}
    points = [(t, v) for t, v, _ in found]
    first, last = points[0][1], points[-1][1]
    gain = _decimal(found[-1][2].get("absoluteValue"))
    rate = _decimal(found[-1][2].get("relativeValue"))
    step = max(1, -(-len(points) // MAX_HISTORY_POINTS))
    shown = points[::step]
    if shown[-1] != points[-1]:
        shown.append(points[-1])

    def at(ms: int) -> str:
        return datetime.fromtimestamp(ms / 1000, tz=UTC).isoformat(timespec="minutes")

    summary: dict[str, Any] = {
        "timeframe": timeframe,
        "start": {"at": at(points[0][0]), "value": _money(first)},
        "end": {"at": at(points[-1][0]), "value": _money(last)},
        "value_change": _money(last - first),
        "highest": _money(max(v for _, v in points)),
        "lowest": _money(min(v for _, v in points)),
        "points": [{"at": at(t), "value": _money(v)} for t, v in shown],
        "note": (
            "value_change is the raw difference in the investments' value: deposits, "
            "withdrawals, buys and sells move it too, so it is not the gain."
        ),
    }
    if gain is not None:
        summary["performance"] = {"amount": _money(gain)}
        if rate is not None:
            summary["performance"]["percent"] = float(
                (rate * 100).quantize(Decimal("0.01"), ROUND_HALF_UP)
            )
        summary["note"] += (
            " performance is Trade Republic's own gain over the period, as its app's chart "
            "shows it: give that one as the gain."
        )
    return summary


def transaction_view(item: dict[str, Any], tz: ZoneInfo) -> dict[str, Any]:
    at = _timestamp(item.get("timestamp"))
    amount = item.get("amount") or {}
    shown = {
        "at": at.astimezone(tz).isoformat(timespec="minutes") if at else None,
        "title": item.get("title"),
        "subtitle": item.get("subtitle"),
        "amount": amount.get("value"),
        "currency": amount.get("currency"),
        "type": item.get("eventType"),
        "status": item.get("status"),
    }
    return {key: value for key, value in shown.items() if value not in (None, "")}


def build_trade_republic_tools(tr: TradeRepublic | None, timezone: str) -> list[Tool]:
    if tr is None:
        return []
    tz = ZoneInfo(timezone)

    async def trade_republic_login(args: dict[str, Any], ctx: ToolContext) -> dict[str, Any]:
        if ctx.scheduled and not ctx.approved_plan:
            raise ToolError(
                "A Trade Republic login needs the user at their phone: not from a task. " + RELOGIN
            )
        return await tr.login(args.get("code") or None)

    async def get_portfolio(args: dict[str, Any], ctx: ToolContext) -> dict[str, Any]:
        found = await tr.portfolio()
        ctx.account_read = True
        return found

    async def get_history(args: dict[str, Any], ctx: ToolContext) -> dict[str, Any]:
        found = await tr.history(str(args.get("timeframe") or "1m"))
        ctx.account_read = True
        return found

    async def get_transactions(args: dict[str, Any], ctx: ToolContext) -> dict[str, Any]:
        days = min(max(int(args.get("days", 90)), 1), 3650)
        limit = min(max(int(args.get("limit", 50)), 1), MAX_TRANSACTIONS)
        since = datetime.now(UTC) - timedelta(days=days)
        items = await tr.transactions(since, limit)
        ctx.account_read = True
        found: dict[str, Any] = {"transactions": [transaction_view(i, tz) for i in items]}
        if len(items) >= limit:
            found["note"] = f"Only the latest {limit}: ask with a higher limit for more."
        return found

    expiry = (
        " When the connection must be redone, the error says so: tell the user instead of "
        "giving up."
    )
    return [
        Tool(
            name="trade_republic_login",
            description=(
                "Connect to the user's Trade Republic account, when a Trade Republic tool says "
                'the connection must be redone and the user asks for it ("connect Trade '
                'Republic"). Trade Republic then asks the user to confirm on their phone, in '
                "its app, and this waits for it a little while: connected, go on with what "
                "they asked before the login. If it asks for an authenticator code instead, "
                "call again with code. Answers at once when already connected."
            ),
            input_schema={
                "type": "object",
                "properties": {
                    "code": {
                        "type": "string",
                        "description": "The authenticator app's code, only when asked for.",
                    }
                },
            },
            handler=trade_republic_login,
        ),
        Tool(
            name="get_trade_republic_portfolio",
            description=(
                "The user's Trade Republic investments now, read-only: each position (name, "
                "ISIN, quantity, average buy price, current price, value, unrealized gain in "
                "euros and percent), the totals, the cash, and the total in euros. After it, "
                "no new site opens in this request." + expiry
            ),
            input_schema={"type": "object", "properties": {}},
            handler=get_portfolio,
        ),
        Tool(
            name="get_trade_republic_portfolio_history",
            description=(
                "How the user's Trade Republic investments did over a period (1d, 5d, 1m, 6m, "
                "1y or max): Trade Republic's own gain over it (performance, as in its app), "
                "and the value's start, end, highest, lowest and a few points. For a week ask "
                "5d; for three months, 6m and say so." + expiry
            ),
            input_schema={
                "type": "object",
                "properties": {"timeframe": {"type": "string", "enum": list(TIMEFRAMES)}},
                "required": ["timeframe"],
            },
            handler=get_history,
        ),
        Tool(
            name="get_trade_republic_transactions",
            description=(
                "The user's Trade Republic transactions, newest first, read-only: buys, sells, "
                "savings plans, dividends, interest, deposits, withdrawals and card payments, "
                "each with its date, title, amount and status, over the last days (90 by "
                "default), up to limit (50 by default, 200 at most)." + expiry
            ),
            input_schema={
                "type": "object",
                "properties": {
                    "days": {"type": "integer", "minimum": 1, "maximum": 3650},
                    "limit": {"type": "integer", "minimum": 1, "maximum": MAX_TRANSACTIONS},
                },
            },
            handler=get_transactions,
            # Card payments and transfers carry names and labels others wrote.
            taints=True,
        ),
    ]
