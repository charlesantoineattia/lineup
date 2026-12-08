#!/usr/bin/env python3
"""The third-party images of the Compose files, pinned by digest (docs/deployment.md, "The
images"). Standard library only; asks the registries directly, no Docker needed.

    python3 scripts/pin_images.py            each image's digest, refreshed for its tag
    python3 scripts/pin_images.py caddy      only the images whose name holds "caddy"
    python3 scripts/pin_images.py --check    exit 1 when an image is not pinned (no network)
    python3 scripts/pin_images.py --sizes    the compressed size of each image, per platform

A reference is `name:tag@sha256:<digest>`: the tag says what it follows (caddy:2, a
version), the digest what is run. To move to another version, change the tag and run this
again; to take a tag's newest build (a security fix of caddy:2), just run it. The digest is
the multi-platform index's, so amd64 and arm64 machines both pull the image made for them.
Our own images (ghcr.io/robinalexandre/lineup*) are not pinned here: their tag is the
release (.github/workflows/images.yml).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FILES = ["docker-compose.yml", "compose/*.yml", "deploy/hostinger.yml"]
OURS = "ghcr.io/robinalexandre/lineup"
PLATFORMS = ["linux/amd64", "linux/arm64"]
# `image: ref` or `image: ${VARIABLE:-ref}`; the reference ends at a space, a brace or a quote.
IMAGE = re.compile(
    r"(?P<head>^\s*image:\s*[\"']?(?:\$\{[A-Z][A-Z0-9_]*:-)?)(?P<ref>[^\s}\"'$]+)", re.M
)
DIGEST = re.compile(r"@sha256:[0-9a-f]{64}$")
INDEX_TYPES = [
    "application/vnd.oci.image.index.v1+json",
    "application/vnd.docker.distribution.manifest.list.v2+json",
]
MANIFEST_TYPES = [
    "application/vnd.oci.image.manifest.v1+json",
    "application/vnd.docker.distribution.manifest.v2+json",
]


def compose_files(root: Path = ROOT) -> list[Path]:
    return sorted({p for pattern in FILES for p in root.glob(pattern)})


def references(text: str) -> list[str]:
    """Every third-party image reference of a Compose file, in order."""
    return [m["ref"] for m in IMAGE.finditer(text) if not is_ours(m["ref"])]


def is_ours(ref: str) -> bool:
    return ref.startswith(OURS) or ref.startswith("*")


def split(ref: str) -> tuple[str, str, str]:
    """(registry, repository, tag) of a reference, its digest left out."""
    name = DIGEST.sub("", ref)
    first, _, rest = name.partition("/")
    if rest and ("." in first or ":" in first or first == "localhost"):
        registry, path = first, rest
    else:
        registry, path = "registry-1.docker.io", name
        if "/" not in path:
            path = f"library/{path}"
    repository, _, tag = path.partition(":")
    return registry, repository, tag or "latest"


class Registry:
    """Anonymous reads of a registry's manifests, with the bearer token it asks for."""

    def __init__(self) -> None:
        self.tokens: dict[tuple[str, str], str] = {}

    def _request(
        self, registry: str, repository: str, reference: str, accept: list[str], head: bool
    ):
        url = f"https://{registry}/v2/{repository}/manifests/{reference}"
        headers = {"Accept": ", ".join(accept), "User-Agent": "lineup-pin-images"}
        token = self.tokens.get((registry, repository))
        if token:
            headers["Authorization"] = f"Bearer {token}"
        request = urllib.request.Request(url, headers=headers, method="HEAD" if head else "GET")
        try:
            return urllib.request.urlopen(request, timeout=30)  # noqa: S310 (https only)
        except urllib.error.HTTPError as error:
            challenge = error.headers.get("WWW-Authenticate", "")
            if error.code != 401 or token or not challenge.startswith("Bearer "):
                raise
            self.tokens[(registry, repository)] = self._token(challenge)
            return self._request(registry, repository, reference, accept, head)

    @staticmethod
    def _token(challenge: str) -> str:
        fields = dict(re.findall(r'(\w+)="([^"]*)"', challenge))
        query = "&".join(f"{k}={fields[k]}" for k in ("service", "scope") if k in fields)
        with urllib.request.urlopen(f"{fields['realm']}?{query}", timeout=30) as reply:  # noqa: S310
            body = json.load(reply)
        return body.get("token") or body["access_token"]

    def digest(self, ref: str) -> str:
        registry, repository, tag = split(ref)
        with self._request(registry, repository, tag, INDEX_TYPES + MANIFEST_TYPES, True) as r:
            digest = r.headers.get("Docker-Content-Digest")
        if not digest:
            with self._request(registry, repository, tag, INDEX_TYPES + MANIFEST_TYPES, False) as r:
                digest = "sha256:" + hashlib.sha256(r.read()).hexdigest()
        return digest

    def manifest(self, ref: str, reference: str) -> dict:
        registry, repository, _ = split(ref)
        with self._request(
            registry, repository, reference, INDEX_TYPES + MANIFEST_TYPES, False
        ) as r:
            return json.load(r)

    def sizes(self, ref: str) -> dict[str, int]:
        """The compressed size (layers and config) of each platform the image has."""
        reference = DIGEST.search(ref)
        index = self.manifest(ref, reference.group(0)[1:] if reference else split(ref)[2])
        if "manifests" not in index:
            return {"(one platform)": _size(index)}
        sizes = {}
        for entry in index["manifests"]:
            p = entry.get("platform", {})
            platform = f"{p.get('os')}/{p.get('architecture')}"
            if platform in PLATFORMS and platform not in sizes:
                sizes[platform] = _size(self.manifest(ref, entry["digest"]))
        return sizes


def _size(manifest: dict) -> int:
    return manifest["config"]["size"] + sum(layer["size"] for layer in manifest["layers"])


def pin(text: str, resolve, only: str = "") -> str:
    """The text with each third-party reference given the digest `resolve(ref)` returns."""

    def one(match: re.Match) -> str:
        ref = match["ref"]
        if is_ours(ref) or only not in DIGEST.sub("", ref):
            return match.group(0)
        name = DIGEST.sub("", ref)
        if ":" not in name.rsplit("/", 1)[-1]:
            name += ":latest"
        return f"{match['head']}{name}@{resolve(name)}"

    return IMAGE.sub(one, text)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("only", nargs="?", default="", help="only images whose name holds this")
    parser.add_argument("--check", action="store_true", help="fail when one is not pinned")
    parser.add_argument("--sizes", action="store_true", help="compressed size per platform")
    args = parser.parse_args(argv)
    files = compose_files()
    if args.check:
        loose = [
            f"{path.relative_to(ROOT)}: {ref}"
            for path in files
            for ref in references(path.read_text())
            if not DIGEST.search(ref)
        ]
        for line in loose:
            print(f"not pinned: {line}")
        return 1 if loose else 0
    registry = Registry()
    if args.sizes:
        seen = sorted({ref for p in files for ref in references(p.read_text()) if args.only in ref})
        for ref in seen:
            sizes = registry.sizes(ref)
            shown = ", ".join(f"{k} {v / 1e6:.0f} MB" for k, v in sorted(sizes.items()))
            print(f"{DIGEST.sub('', ref)}: {shown}")
        return 0
    found: dict[str, str] = {}

    def resolve(name: str) -> str:
        if name not in found:
            found[name] = registry.digest(name)
            print(f"{name}@{found[name]}")
        return found[name]

    for path in files:
        text = path.read_text()
        pinned = pin(text, resolve, args.only)
        if pinned != text:
            path.write_text(pinned)
    return 0


if __name__ == "__main__":
    sys.exit(main())
