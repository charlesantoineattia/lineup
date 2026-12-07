"""An Aqara camera through Aqara's cloud, as its phone app talks to it: wake it or put it
back to sleep (its video switch) and turn it (docs/home-devices.md#cameras).

Aqara has no public API for this: the calls are the app's own, signed with the app's id and
key and the session token of the user's account (scripts/aqara_login.py), as community
projects worked them out. They are unofficial, may change or stop without notice, and
using them may not be allowed by Aqara's terms. That token opens the camera: it is never
returned, quoted in an error or logged.
"""

from __future__ import annotations

import asyncio
import base64
import hashlib
import json
import time
import uuid
from typing import Any

import httpx

from lineup_agent.tools.base import ToolError

# Aqara's servers by the account's region (AQARA_REGION).
SERVERS = {
    "EU": "https://rpc-ger.aqara.com",
    "US": "https://aiot-rpc-usa.aqara.com",
    "CN": "https://aiot-rpc.aqara.cn",
}
# The Android app's own id and signing key: shared by every user, not the account's secret.
APP_ID = "7be1984f0556276133336839"
APP_KEY = "Jddz01kIORDYrBzqGYgpUXKBnIHfW8E3"  # noqa: S105 - published in the app
LOGIN_PATH = "/app/v1.0/lumi/user/login"
DEVICES_PATH = "/app/v1.0/lumi/app/position/device/query"
READ_PATH = "/app/v1.0/lumi/res/query/by/resourceId"
WRITE_PATH = "/app/v1.0/lumi/res/write"
OPERATE_PATH = "/app/v1.0/lumi/devex/camera/operate"
VIDEO_SWITCH = "14.74.85"
DIRECTIONS = ("left", "right", "up", "down")
LOGIN_AGAIN = "run scripts/aqara_login.py again"
_LOGGED_OUT = {108, 109, 802, 804}
# Just out of its privacy mode, the camera refuses moves (code 302) while its lens comes out.
MOVE_TRIES = 3
MOVE_RETRY = 2.0


class LoggedOut(ToolError):
    """Aqara no longer takes the session: trying again changes nothing."""


class AqaraCloud:
    def __init__(
        self,
        http: httpx.AsyncClient,
        token: str | None,
        phone_id: str | None = None,
        region: str = "EU",
    ) -> None:
        if region not in SERVERS:
            raise ValueError(f"Aqara region is one of: {', '.join(SERVERS)}.")
        self._http = http
        self._token = token
        self._region = region
        self._server = SERVERS[region]
        self.phone_id = phone_id or str(uuid.uuid4()).upper()

    def _headers(self, signed: str) -> dict[str, str]:
        nonce = uuid.uuid4().hex
        now = str(round(time.time() * 1000))
        token = f"&Token={self._token}" if self._token else ""
        source = f"Appid={APP_ID}&Nonce={nonce}&Time={now}{token}&{signed}&{APP_KEY}"
        headers = {
            "User-Agent": "okhttp/4.12.0",
            "App-Version": "6.1.6",
            "Sys-Type": "1",
            "Lang": "en",
            # The device Aqara's cloud has known since the first login: kept across the
            # project's rename, so an existing session isn't seen as a new phone.
            "Phone-Model": "intelligent-home-agent##Server",
            "PhoneId": self.phone_id,
            "Area": self._region,
            "Appid": APP_ID,
            "Nonce": nonce,
            "Time": now,
            "Content-Type": "application/json",
            "Sign": hashlib.md5(source.encode()).hexdigest(),  # noqa: S324 - Aqara's scheme
        }
        if self._token:
            headers["Token"] = self._token
        return headers

    async def call(self, path: str, body: dict[str, Any] | None = None, query: str = "") -> Any:
        # The server checks the signature against the body's exact bytes.
        sent = json.dumps(body) if body is not None else None
        try:
            resp = await self._http.request(
                "POST" if sent is not None else "GET",
                f"{self._server}{path}" + (f"?{query}" if query else ""),
                content=sent,
                headers=self._headers(sent if sent is not None else query),
                timeout=20,
            )
            data = resp.json()
        except (httpx.HTTPError, ValueError):
            raise ToolError("Aqara did not answer.") from None
        code = data.get("code") if isinstance(data, dict) else None
        if code in _LOGGED_OUT:
            raise LoggedOut(f"Aqara refused the login: {LOGIN_AGAIN}.")
        if resp.status_code != 200 or code != 0:
            raise ToolError(f"Aqara refused the request (HTTP {resp.status_code}, code {code}).")
        return data.get("result")

    async def login(self, email: str, password: str) -> str:
        """The account's user id; the session token is kept for the next calls. Needs the
        ``cryptography`` package (the ``hub`` or ``crypt`` extra)."""
        from cryptography.hazmat.primitives import serialization
        from cryptography.hazmat.primitives.asymmetric import padding

        key = serialization.load_pem_public_key(_LOGIN_KEY)
        digest = hashlib.md5(password.encode()).hexdigest().encode()  # noqa: S324
        sealed = base64.b64encode(key.encrypt(digest, padding.PKCS1v15())).decode()  # type: ignore[union-attr]
        result = await self.call(
            LOGIN_PATH, {"account": email, "encryptType": 2, "password": sealed}
        )
        if not isinstance(result, dict) or not result.get("token"):
            raise ToolError("Aqara gave no session.")
        self._token = str(result["token"])
        return str(result.get("userId") or "")

    @property
    def token(self) -> str | None:
        return self._token

    async def cameras(self) -> list[dict[str, str]]:
        result = await self.call(DEVICES_PATH, query="size=300&startIndex=0")
        devices = result.get("devices") if isinstance(result, dict) else None
        return [
            {"did": str(d["did"]), "name": str(d.get("deviceName") or ""), "model": d["model"]}
            for d in devices or []
            if isinstance(d, dict) and d.get("did") and "camera" in str(d.get("model"))
        ]


class AqaraCamera:
    def __init__(self, cloud: AqaraCloud, did: str) -> None:
        self._cloud = cloud
        self._did = did

    async def awake(self) -> bool:
        result = await self._cloud.call(
            READ_PATH, {"data": [{"options": [VIDEO_SWITCH], "subjectId": self._did}]}
        )
        for item in result if isinstance(result, list) else []:
            if isinstance(item, dict) and item.get("resourceId") == VIDEO_SWITCH:
                return str(item.get("value")) == "1"
        raise ToolError("Aqara did not say whether the camera is asleep.")

    async def set_awake(self, on: bool) -> None:
        await self._cloud.call(
            WRITE_PATH, {"data": {VIDEO_SWITCH: "1" if on else "0"}, "subjectId": self._did}
        )

    async def turn(self, direction: str, seconds: float) -> None:
        """Turn for that long, then stop; the stop is sent even when the wait is cut. A refused
        start or stop is sent again a few times."""
        if direction not in DIRECTIONS:
            raise ToolError(f"direction is one of: {', '.join(DIRECTIONS)}.")
        await self._insist(f"{direction}_always")
        try:
            await asyncio.sleep(seconds)
        finally:
            await asyncio.shield(self._insist("stop"))

    async def _insist(self, action: str) -> None:
        for attempt in range(1, MOVE_TRIES + 1):
            try:
                await self._operate(action)
                return
            except LoggedOut:
                raise
            except ToolError:
                if attempt == MOVE_TRIES:
                    raise
            await asyncio.sleep(MOVE_RETRY)

    async def _operate(self, action: str) -> None:
        await self._cloud.call(
            OPERATE_PATH, {"method": "ctrl_ptz", "params": {"action": action}, "did": self._did}
        )


# Aqara's public key for the login password, as its app ships it.
_LOGIN_KEY = b"""-----BEGIN PUBLIC KEY-----
MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQCG46slB57013JJs4Vvj5cVyMpR
9b+B2F+YJU6qhBEYbiEmIdWpFPpOuBikDs2FcPS19MiWq1IrmxJtkICGurqImRUt
4lP688IWlEmqHfSxSRf2+aH0cH8VWZ2OaZn5DWSIHIPBF2kxM71q8stmoYiV0oZs
rZzBHsMuBwA4LQdxBwIDAQAB
-----END PUBLIC KEY-----"""
