#!/usr/bin/env python3
"""The updater of the Hostinger path (deploy/hostinger.yml, docs/updates.md): the one container
that holds the Docker socket, and so could do anything root can on the server. What keeps it
to updates is this file, and what it takes in:

- Its only input is a file of root's: ``request`` in the volume it shares with the warden,
  written once the warden checked the agent's ask against the project's published releases
  (deploy/setup_drop.py, UpdateRelay). It holds ``v<MAJOR.MINOR.PATCH>``, read again here.
- No network (``network_mode: none``): it talks to the Docker socket and nothing else.
- ``Docker`` allows a short list of calls, checked on every one: pull the project's own images
  (``IMAGES``) at a release's tag, read this project's containers and images, and stop, rename,
  create, start, connect and remove containers of this project's ``SERVICES``, each created
  only from its own image at that tag. No exec, no build, no volume, no other image, no other
  project.

An update: the release's images pulled; ``files``, ``warden``, ``agent`` and ``kb`` each
recreated from theirs with their own settings, the old container kept aside under another
name; then the agent must be healthy within ``--minutes``. If it is, the old containers go and
the images are tagged with their major version, so that Docker Manager starting the project
again keeps them. If not, the new containers go and the old ones come back (rolled back).
Each step is written in ``status.json`` beside the request, which the warden copies for the
agent.

The updater itself is not recreated: it changes when the project is deployed again from
Docker Manager. Standard library only.
"""

from __future__ import annotations

import argparse
import copy
import http.client
import json
import os
import re
import socket
import stat
import sys
import time
from collections.abc import Callable
from pathlib import Path
from typing import Any
from urllib.parse import urlencode

IMAGE = "ghcr.io/robinalexandre/lineup"
KB_IMAGE = "ghcr.io/robinalexandre/lineup-kb"
# Each service's image, published for every release under the same tag. Recreated in this
# order (the files the others read first), rolled back in the reverse.
IMAGES = {"files": IMAGE, "warden": IMAGE, "agent": IMAGE, "kb": KB_IMAGE}
SERVICES = tuple(IMAGES)
_REPOS = "|".join(re.escape(image) for image in sorted(set(IMAGES.values())))
RELEASE = re.compile(r"v(\d{1,4})\.(\d{1,4})\.(\d{1,4})")
_ID = r"[0-9a-f]{12,64}"
_NAME = r"[A-Za-z0-9][A-Za-z0-9_.-]{0,127}"
# What a call may be, and nothing else (Docker.call checks each one).
ALLOWED = (
    ("GET", re.compile(r"/containers/json")),
    ("GET", re.compile(rf"/containers/({_ID}|{_NAME})/json")),
    ("GET", re.compile(rf"/images/({_ID}|sha256:{_ID})/json")),
    ("POST", re.compile(r"/images/create")),
    ("POST", re.compile(rf"/images/({_REPOS}):\d+\.\d+\.\d+/tag")),
    ("POST", re.compile(r"/containers/create")),
    ("POST", re.compile(rf"/containers/{_ID}/(stop|start|rename|wait)")),
    ("POST", re.compile(rf"/networks/({_ID}|{_NAME})/connect")),
    ("DELETE", re.compile(rf"/containers/{_ID}")),
)
# Container settings an image gives: left to the new image when the container kept the old
# image's own, so the new release's defaults apply.
FROM_IMAGE = ("Cmd", "Entrypoint", "WorkingDir", "User", "Healthcheck", "ExposedPorts")
FROM_IMAGE += ("Volumes", "StopSignal", "Shell", "OnBuild")


class Refused(Exception):
    """A call or a request the updater never makes."""


class Docker:
    """The Docker Engine API over its socket, for the calls ``ALLOWED`` names only."""

    def __init__(self, socket_path: str = "/var/run/docker.sock", timeout: float = 600) -> None:
        self.socket_path, self.timeout = socket_path, timeout

    def _connection(self) -> http.client.HTTPConnection:
        path, timeout = self.socket_path, self.timeout

        class Connection(http.client.HTTPConnection):
            def connect(self) -> None:
                sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                sock.settimeout(timeout)
                sock.connect(path)
                self.sock = sock

        return Connection("localhost", timeout=timeout)

    def call(
        self, method: str, path: str, query: dict[str, str] | None = None, body: Any = None
    ) -> tuple[int, Any]:
        allowed(method, path, query, body)
        connection = self._connection()
        try:
            target = path + ("?" + urlencode(query) if query else "")
            data = json.dumps(body).encode() if body is not None else None
            headers = {"Content-Type": "application/json"} if data is not None else {}
            connection.request(method, target, body=data, headers=headers)
            response = connection.getresponse()
            raw = response.read()
        finally:
            connection.close()
        text = raw.decode(errors="replace")
        try:
            return response.status, json.loads(text) if text.strip() else None
        except ValueError:
            # A pull answers a stream of JSON lines.
            return response.status, [json.loads(ln) for ln in text.splitlines() if ln.strip()]


def allowed(method: str, path: str, query: dict[str, str] | None, body: Any) -> None:
    """Refused unless the call is one ``ALLOWED`` names, with what it may carry."""
    if not any(m == method and rule.fullmatch(path) for m, rule in ALLOWED):
        raise Refused(f"{method} {path}: not a call the updater makes")
    query = query or {}
    if path == "/images/create":
        if query.get("fromImage") not in IMAGES.values() or not re.fullmatch(
            r"\d+\.\d+\.\d+", query.get("tag", "")
        ):
            raise Refused("a pull of another image than the project's release")
    if path.endswith("/tag"):
        repo = query.get("repo", "")
        if (
            repo not in IMAGES.values()
            or not path.startswith(f"/images/{repo}:")
            or not query.get("tag", "").isdigit()
        ):
            raise Refused("a tag other than the image's major version")
    if path == "/containers/create":
        labels = (body or {}).get("Labels") or {}
        service = labels.get("com.docker.compose.service")
        if service not in IMAGES:
            raise Refused("a container of another service")
        image = (body or {}).get("Image", "")
        if not re.fullmatch(rf"{re.escape(IMAGES[service])}:\d+\.\d+\.\d+", image):
            raise Refused("a container of another image than its service's release")
        # None of the services it recreates runs privileged or with the socket: a body that
        # would is not one of theirs.
        host = (body or {}).get("HostConfig") or {}
        mounts = [
            *(host.get("Binds") or []),
            *(m.get("Source", "") for m in host.get("Mounts") or []),
        ]
        if host.get("Privileged") or any("docker.sock" in str(m) for m in mounts):
            raise Refused("a privileged container, or one with the Docker socket")


class Updater:
    def __init__(
        self,
        docker: Any,
        queue: Path,
        *,
        me: str,
        minutes: float = 5,
        clock: Callable[[], float] = time.time,
        sleep: Callable[[float], None] = time.sleep,
    ) -> None:
        self.docker, self.queue, self.me = docker, queue, me
        self.minutes = minutes
        self.clock, self.sleep = clock, sleep

    # --- Calls -------------------------------------------------------------------------

    def get(self, path: str, query: dict[str, str] | None = None) -> Any:
        status, data = self.docker.call("GET", path, query)
        if status != 200:
            raise RuntimeError(f"GET {path}: {status}")
        return data

    def post(self, path: str, query: dict[str, str] | None = None, body: Any = None) -> Any:
        status, data = self.docker.call("POST", path, query, body)
        if status not in (200, 201, 204, 304):
            raise RuntimeError(f"POST {path}: {status} {data}")
        return data

    # --- Status ------------------------------------------------------------------------

    def say(self, state: str, version: str, previous: str, reason: str | None = None) -> None:
        status = {
            "state": state,
            "version": version,
            "from": previous,
            "reason": reason,
            "at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(self.clock())),
        }
        temporary = self.queue / ".status.json.new"
        temporary.write_text(json.dumps(status) + "\n")
        os.chmod(temporary, 0o600)
        os.replace(temporary, self.queue / "status.json")
        print(f"updater: {state} {version}{' (' + reason + ')' if reason else ''}", flush=True)

    # --- The project -------------------------------------------------------------------

    def project(self) -> str:
        """This container's own Compose project: the only one it touches."""
        labels = self.get(f"/containers/{self.me}/json")["Config"]["Labels"] or {}
        name = labels.get("com.docker.compose.project")
        if not name:
            raise Refused("this container is not in a Compose project")
        return name

    def containers(self, project: str) -> dict[str, dict]:
        filters = json.dumps({"label": [f"com.docker.compose.project={project}"]})
        listed = self.get("/containers/json", {"all": "1", "filters": filters})
        found: dict[str, dict] = {}
        for summary in listed:
            service = (summary.get("Labels") or {}).get("com.docker.compose.service")
            if service in SERVICES:
                found[service] = self.get(f"/containers/{summary['Id']}/json")
        return found

    def running_version(self, agent: dict) -> str:
        """The release the agent's image says it is (its version label)."""
        image = self.get(f"/images/{agent['Image']}/json")
        version = (image.get("Config", {}).get("Labels") or {}).get(
            "org.opencontainers.image.version", ""
        )
        if not re.fullmatch(r"\d+\.\d+\.\d+", version):
            raise Refused(f"the running image names no release ({version!r})")
        return version

    def pull(self, version: str, repo: str = IMAGE) -> None:
        """The release's image, pulled from the registry the project publishes to."""
        status, events = self.docker.call(
            "POST", "/images/create", {"fromImage": repo, "tag": version}
        )
        events = events if isinstance(events, list) else [events]
        if status != 200 or any(isinstance(e, dict) and e.get("error") for e in events):
            raise RuntimeError(f"the pull of {repo}:{version} failed")

    # --- Recreating ----------------------------------------------------------------------

    def create_body(self, info: dict, old_image: dict, image: str) -> dict:
        """The container as Compose made it, from ``image``: what the old image gave left to
        the new one."""
        config = copy.deepcopy(info["Config"])
        given = old_image.get("Config") or {}
        config.pop("Hostname", None)
        config["Image"] = image
        for key in FROM_IMAGE:
            if key in config and config.get(key) == given.get(key):
                config.pop(key)
        if config.get("Env"):
            inherited = set(given.get("Env") or [])
            config["Env"] = [e for e in config["Env"] if e not in inherited]
        config["Labels"] = {
            k: v
            for k, v in (config.get("Labels") or {}).items()
            if not k.startswith("org.opencontainers.")
        }
        host = copy.deepcopy(info["HostConfig"])
        networks = info.get("NetworkSettings", {}).get("Networks") or {}
        mode = host.get("NetworkMode", "")
        first = mode if mode in networks else None
        body = {**config, "HostConfig": host}
        if first:
            body["NetworkingConfig"] = {"EndpointsConfig": {first: self._endpoint(info, first)}}
        return body

    def _endpoint(self, info: dict, network: str) -> dict:
        settings = info["NetworkSettings"]["Networks"][network]
        short = info["Id"][:12]
        endpoint: dict[str, Any] = {
            "Aliases": [a for a in settings.get("Aliases") or [] if a != short],
        }
        if settings.get("IPAMConfig"):
            endpoint["IPAMConfig"] = settings["IPAMConfig"]
        return endpoint

    def recreate(self, info: dict, image: str, version: str) -> tuple[str, str]:
        """``info``'s container made again from ``image``: (the old id, the new id). The old
        one stopped and renamed aside, kept for a roll back."""
        old_id, name = info["Id"], info["Name"].lstrip("/")
        old_image = self.get(f"/images/{info['Image']}/json")
        body = self.create_body(info, old_image, image)
        self.post(f"/containers/{old_id}/stop", {"t": "30"})
        self.post(f"/containers/{old_id}/rename", {"name": f"{name}-before-{version}"})
        new_id = None
        try:
            new_id = self.post("/containers/create", {"name": name}, body)["Id"]
            networks = info.get("NetworkSettings", {}).get("Networks") or {}
            for network in networks:
                if network != info["HostConfig"].get("NetworkMode"):
                    endpoint = self._endpoint(info, network)
                    self.post(
                        f"/networks/{network}/connect",
                        body={"Container": new_id, "EndpointConfig": endpoint},
                    )
            self.post(f"/containers/{new_id}/start")
        except (RuntimeError, OSError, KeyError, TypeError):
            # This one put back as it was before the error goes up to the roll back.
            if new_id:
                self.remove(new_id)
            self.post(f"/containers/{old_id}/rename", {"name": name})
            self.post(f"/containers/{old_id}/start")
            raise
        return old_id, new_id

    def healthy(self, service: str, container: str) -> bool:
        """The agent healthy (its image's check), the others running, within the minutes."""
        if service == "files":
            waited = self.post(f"/containers/{container}/wait")
            return isinstance(waited, dict) and waited.get("StatusCode") == 0
        deadline = self.clock() + self.minutes * 60
        while self.clock() < deadline:
            state = self.get(f"/containers/{container}/json")["State"]
            health = (state.get("Health") or {}).get("Status")
            if state.get("Running") and (
                health == "healthy" or (health is None and service != "agent")
            ):
                return True
            self.sleep(5)
        return False

    def remove(self, container: str) -> None:
        status, _ = self.docker.call("DELETE", f"/containers/{container}", {"force": "1"})
        if status not in (204, 404):
            raise RuntimeError(f"DELETE {container}: {status}")

    def roll_back(self, done: list[tuple[str, str, str, str]]) -> bool:
        """The new containers gone, the old ones back under their names and started."""
        ok = True
        for service, name, old_id, new_id in reversed(done):
            try:
                self.remove(new_id)
                self.post(f"/containers/{old_id}/rename", {"name": name})
                self.post(f"/containers/{old_id}/start")
                ok = self.healthy(service, old_id) and ok
            except (RuntimeError, OSError) as error:
                print(f"updater: rolling back {service} failed: {error}", flush=True)
                ok = False
        return ok

    # --- An update -----------------------------------------------------------------------

    def install(self, version: str) -> str:
        project = self.project()
        found = self.containers(project)
        if "agent" not in found:
            raise Refused("no agent in this project")
        current = self.running_version(found["agent"])
        new, now = tuple(map(int, version.split("."))), tuple(map(int, current.split(".")))
        if new[0] != now[0] or new <= now:
            raise Refused(f"{version} is not a later release of {now[0]}.x than {current}")
        self.say("fetching", version, current)
        # Every image first: a release one of them lacks changes nothing.
        repos = sorted({IMAGES[service] for service in found})
        try:
            for repo in repos:
                self.pull(version, repo)
        except (RuntimeError, OSError, KeyError) as error:
            print(f"updater: {error}", flush=True)
            self.say("failed", version, current, "download")
            return "failed"
        self.say("restarting", version, current)
        done: list[tuple[str, str, str, str]] = []
        ok = True
        try:
            for service in SERVICES:
                if service not in found:
                    continue
                info = found[service]
                name = info["Name"].lstrip("/")
                image = f"{IMAGES[service]}:{version}"
                old_id, new_id = self.recreate(info, image, version)
                done.append((service, name, old_id, new_id))
                if service == "files" and not self.healthy(service, new_id):
                    ok = False
                    break
            if ok:
                self.say("checking", version, current)
                ok = all(
                    self.healthy(service, new_id)
                    for service, _, _, new_id in done
                    if service != "files"
                )
        except (RuntimeError, OSError, KeyError) as error:
            print(f"updater: {error}", flush=True)
            ok = False
        if ok:
            for _, _, old_id, _ in done:
                self.remove(old_id)
            for repo in repos:
                self.post(f"/images/{repo}:{version}/tag", {"repo": repo, "tag": str(new[0])})
            self.say("done", version, current)
            return "done"
        if self.roll_back(done):
            self.say("rolled_back", version, current, "unhealthy")
            return "rolled_back"
        self.say("broken", version, current, "unhealthy")
        return "broken"

    def take(self) -> str | None:
        """The warden's request, if there is one: read, removed, installed."""
        path = self.queue / "request"
        if not os.path.lexists(path):
            return None
        try:
            text = read_request(path)
            return self.install(text[1:])
        except Refused as error:
            print(f"updater: refused: {error}", flush=True)
            return "refused"
        finally:
            path.unlink(missing_ok=True)

    def run(self, interval: float = 5) -> None:
        print("updater: waiting for an update the warden hands on", flush=True)
        while True:
            try:
                self.take()
            except Exception as error:  # noqa: BLE001 (it keeps waiting for the next one)
                print(f"updater: {type(error).__name__}: {error}", flush=True)
            self.sleep(interval)


def read_request(path: Path) -> str:
    """The warden's file: root's, plain, small, ``v<MAJOR.MINOR.PATCH>``."""
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != 0 or info.st_size > 64:
            raise Refused("request: not root's small plain file")
        text = os.read(fd, 65).decode(errors="replace").strip()
    finally:
        os.close(fd)
    if not RELEASE.fullmatch(text):
        raise Refused("request: not v<MAJOR.MINOR.PATCH>")
    return text


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--queue", type=Path, required=True, help="shared with the warden")
    parser.add_argument("--socket", default="/var/run/docker.sock")
    parser.add_argument("--minutes", type=float, default=5, help="for the agent to answer")
    args = parser.parse_args(argv)
    me = os.environ.get("HOSTNAME", "")
    if not re.fullmatch(r"[0-9a-f]{12,64}", me):
        print("updater: HOSTNAME is not this container's id", file=sys.stderr)
        return 1
    Updater(Docker(args.socket), args.queue, me=me, minutes=args.minutes).run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
