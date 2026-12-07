"""Connect the agent to your Aqara account once, for an Aqara camera (docs/home-devices.md).

    python scripts/aqara_login.py --region EU

Asks for the Aqara account's email and password (an account made with "Sign in with Apple"
needs a password set in the Aqara app first), opens a session on Aqara's server the way
the phone app does, lists the account's cameras, then writes AQARA_TOKEN, AQARA_PHONE_ID
and AQARA_CAMERA_DID to aqara-credentials.env (mode 600) without showing them. Add those
lines to .env, then delete the file. The password is sent to Aqara only and kept nowhere.
Signing out of every device in the Aqara app ends the session.

Aqara has no public API for this: the calls are its phone app's own (unofficial). Needs
the ``cryptography`` package (pip install cryptography, or the "hub" extra).
"""

from __future__ import annotations

import argparse
import asyncio
import getpass
import os
import sys
from pathlib import Path

import httpx

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
from intelligent_home_agent.tools.aqara import SERVERS, AqaraCamera, AqaraCloud  # noqa: E402
from intelligent_home_agent.tools.base import ToolError  # noqa: E402


async def login(region: str, email: str, password: str) -> tuple[str, str, list[dict[str, str]]]:
    """The session token, its phone id, and the account's cameras with their state."""
    async with httpx.AsyncClient() as http:
        cloud = AqaraCloud(http, None, region=region)
        await cloud.login(email, password)
        cameras = await cloud.cameras()
        for camera in cameras:
            awake = await AqaraCamera(cloud, camera["did"]).awake()
            camera["state"] = "awake" if awake else "asleep"
    return cloud.token or "", cloud.phone_id, cameras


def write_secret(path: Path, text: str) -> None:
    """Owner-only from the first byte, never through a link someone left at that path."""
    flags = os.O_WRONLY | os.O_CREAT | os.O_TRUNC | getattr(os, "O_NOFOLLOW", 0)
    fd = os.open(path, flags, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as out:
        # An existing file keeps its mode through O_CREAT: tightened before any byte.
        if hasattr(os, "fchmod"):
            os.fchmod(fd, 0o600)
        out.write(text)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--region", choices=sorted(SERVERS), default="EU")
    parser.add_argument("--out", type=Path, default=Path("aqara-credentials.env"))
    args = parser.parse_args()
    email = input("Aqara account email: ").strip()
    password = getpass.getpass("Aqara password: ")
    try:
        token, phone_id, cameras = asyncio.run(login(args.region, email, password))
    except ToolError as exc:
        sys.exit(f"Login failed: {exc}")
    if not cameras:
        sys.exit("Logged in, but no camera on this account.")
    for index, camera in enumerate(cameras, 1):
        print(f"{index}. {camera['name']} ({camera['model']}), {camera['state']} now")
    chosen = cameras[0]
    if len(cameras) > 1:
        chosen = cameras[int(input("Which one should the agent wake and turn? ")) - 1]
    write_secret(
        args.out,
        f"AQARA_TOKEN={token}\nAQARA_PHONE_ID={phone_id}\nAQARA_CAMERA_DID={chosen['did']}\n"
        f"AQARA_REGION={args.region}\n",
    )
    print(
        f"Connected. Credentials written to {args.out} (not shown here).\n"
        "Add those lines to .env, with AQARA_CAMERA (the camera's name in CAMERAS_RTSP) when "
        "CAMERAS_RTSP holds several cameras, restart the agent, "
        f"then delete {args.out}."
    )


if __name__ == "__main__":
    main()
