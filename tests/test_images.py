"""The images (docs/deployment.md, "The images"): every one we build is published by
.github/workflows/images.yml and named next to its build, every other one is pinned by
digest, and scripts/pin_images.py moves the pins without touching ours."""

import importlib.util
import re
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
OWNER = "ghcr.io/robinalexandre/"


def _load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


pins = _load("pin_images", ROOT / "scripts" / "pin_images.py")
wizard = _load("setup_wizard_for_images", ROOT / "scripts" / "setup.py")
MATRIX = yaml.safe_load((ROOT / ".github" / "workflows" / "images.yml").read_text())["jobs"][
    "image"
]["strategy"]["matrix"]["include"]


def _services():
    for path in pins.compose_files():
        text = path.read_text().replace("!reset", "").replace("!override", "")
        for name, service in (yaml.safe_load(text).get("services") or {}).items():
            yield path, name, service or {}


def test_every_image_of_others_is_pinned_by_digest():
    assert pins.main(["--check"]) == 0
    found = [ref for path in pins.compose_files() for ref in pins.references(path.read_text())]
    assert len(found) > 15  # the pattern still finds them
    assert all(re.search(r":[^/@]+@sha256:[0-9a-f]{64}$", ref) for ref in found), found


def test_every_image_we_build_is_published_and_named_next_to_its_build():
    published = {f"{OWNER}{entry['image']}": (entry["context"], entry["file"]) for entry in MATRIX}
    for path, name, service in _services():
        build = service.get("build")
        if not build or path.name == "docker-compose.yml":
            continue  # the agent: built from the checkout, compose/prebuilt.yml pulls it
        if isinstance(build, str) and build.startswith("https://"):
            # Built from another repository at a fixed commit: pinned by that commit, and
            # published from that same commit when the service names our image (kb).
            assert re.search(r"\.git#[0-9a-f]{40}(:|$)", build), (path.name, name)
            if OWNER in service.get("image", ""):
                image = re.sub(r"\$\{[A-Z_]+:-([^}$]+).*", r"\1", service["image"])
                assert published[image.split(":")[0]] == (build, ""), name
                assert "${LINEUP_IMAGE_TAG:-latest}" in service["image"], name
            continue
        image = re.sub(r"\$\{[A-Z_]+:-([^}$]+).*", r"\1", service["image"])
        image = image.split(":")[0]
        assert image in published, (path.name, name, image)
        context = build if isinstance(build, str) else build.get("context", ".")
        dockerfile = "Dockerfile" if isinstance(build, str) else build.get("dockerfile")
        want_context, want_file = published[image]
        assert Path(context) == Path(want_context), name
        assert Path(context) / (dockerfile or "Dockerfile") == Path(want_file), name
        assert "${LINEUP_IMAGE_TAG:-latest}" in service["image"], name


def test_the_agents_variants_are_the_wizards():
    variants = {e["suffix"]: e for e in MATRIX if e["image"] == "lineup"}
    assert set(variants) == {"", "-full"}

    def args(entry):
        return dict(line.split("=", 1) for line in entry["build-args"].split())

    assert set(args(variants[""])["EXTRAS"].split(",")) == wizard.PUBLISHED_EXTRAS
    full = args(variants["-full"])
    assert set(full["EXTRAS"].split(",")) | {"petkit", "android-tv", "apple"} == (
        wizard.FULL_EXTRAS
    )
    assert set(full["SYSTEM_PACKAGES"].split()) == wizard.FULL_PACKAGES
    # Every optional part of pyproject.toml but the developers' own.
    pyproject = (ROOT / "pyproject.toml").read_text()
    section = pyproject.split("[project.optional-dependencies]")[1].split("\n[")[0]
    extras = set(re.findall(r"^([a-z][a-z-]*) = \[", section, flags=re.M))
    assert extras - {"dev", "crypt", "hub"} == wizard.FULL_EXTRAS


def test_the_wizard_picks_the_published_variant_or_none():
    assert wizard.agent_variant({}) == ""
    assert wizard.agent_variant({"EXTRAS": "documents,subscription"}) == ""
    assert wizard.agent_variant({"EXTRAS": "documents,voice"}) == "full"
    assert wizard.agent_variant({"EXTRAS": "documents,apple", "SYSTEM_PACKAGES": "adb"}) == "full"
    assert wizard.agent_variant({"SYSTEM_PACKAGES": "ffmpeg"}) is None
    assert wizard.agent_variant({"EXTRAS": "documents,something-new"}) is None
    env = {"_COMPOSE": "compose/prebuilt.yml", "EXTRAS": "documents,voice"}
    wizard.finish_compose(env)
    assert env["AGENT_VARIANT"] == "full"
    assert env["COMPOSE_FILE"] == "docker-compose.yml:compose/prebuilt.yml"


def test_the_prebuilt_agent_follows_the_release_and_the_variant():
    text = (ROOT / "compose" / "prebuilt.yml").read_text()
    image = yaml.safe_load(text.replace("!reset", ""))["services"]["agent"]["image"]
    assert image == (
        "${AGENT_IMAGE:-ghcr.io/robinalexandre/lineup:${LINEUP_IMAGE_TAG:-latest}"
        "${AGENT_VARIANT:+-}${AGENT_VARIANT:-}}"
    )


def test_a_pin_takes_the_digest_of_the_tag_and_leaves_ours_alone():
    old = "sha256:" + "a" * 64
    new = "sha256:" + "b" * 64
    text = (
        "services:\n"
        f"  a:\n    image: caddy:2@{old}\n"
        "  b:\n    image: ollama/ollama\n"
        "  c:\n    image: ${BROWSER_IMAGE:-lscr.io/linuxserver/chrome:1-ls2}\n"
        "  d:\n    image: ${CODER_IMAGE:-ghcr.io/robinalexandre/lineup-coder:${T:-latest}}\n"
        "  e:\n    image: *image\n"
    )
    asked = []

    def resolve(name):
        asked.append(name)
        return new

    pinned = pins.pin(text, resolve)
    assert asked == ["caddy:2", "ollama/ollama:latest", "lscr.io/linuxserver/chrome:1-ls2"]
    assert f"image: caddy:2@{new}\n" in pinned
    assert f"image: ollama/ollama:latest@{new}\n" in pinned
    assert f"${{BROWSER_IMAGE:-lscr.io/linuxserver/chrome:1-ls2@{new}}}" in pinned
    assert "lineup-coder:${T:-latest}}" in pinned and "image: *image" in pinned
    # Only the images asked for.
    assert pins.pin(text, resolve, only="ollama").count(new) == 1


def test_a_reference_names_its_registry_repository_and_tag():
    assert pins.split("caddy:2") == ("registry-1.docker.io", "library/caddy", "2")
    assert pins.split("ollama/ollama") == ("registry-1.docker.io", "ollama/ollama", "latest")
    assert pins.split("lscr.io/linuxserver/chrome:1@sha256:" + "c" * 64) == (
        "lscr.io",
        "linuxserver/chrome",
        "1",
    )
