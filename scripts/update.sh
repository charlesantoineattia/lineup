#!/bin/sh
# Updates the agent where it runs: pulls the repository, then rebuilds the stack, leaving the
# coder container (compose/coder.yml, docs/jobs.md) alone unless what it is made of changed:
# its files (coder/, agents/) since the commit it was last built from, or its compose
# settings. Recreating the coder ends every Claude Code session running in it (the Remote
# Control ones included), so an update of something else must not touch it. Without the
# coder it is `git pull && scripts/dc up -d --build`.
#   scripts/update.sh                      pull, the stack, the coder only when it changed
#   UPDATE_CODER=always scripts/update.sh  the coder too, whatever changed
#   UPDATE_PULL=no scripts/update.sh       rebuild what is checked out, without pulling
# Which compose files make the stack is COMPOSE_FILE in .env, as for `docker compose`.
# Compose runs through scripts/dc: with .env, or Doppler when it is set up (docs/secrets.md).
# UPDATE_COMPOSE names another compose command ("podman compose", "docker-compose").
# What the coder was last built from is kept in .coder-deployed (commit and compose hash).
# With the remote browser (compose/browser.yml), the services that run in another
# container's network are put back in its current one, then the browser must answer the agent
# (scripts/browser-check.sh): an update that leaves it unreachable fails, saying why.
set -eu
cd "$(dirname "$0")/.."
compose=${UPDATE_COMPOSE:-scripts/dc}
STATE=.coder-deployed

if [ "${UPDATE_PULL:-yes}" != no ] && [ "${UPDATE_PULLED:-}" != yes ]; then
  git pull --ff-only
  # The pull may have changed this very script: run the new one.
  UPDATE_PULLED=yes exec sh "$0" "$@"
fi

services=$($compose config --services)

has_service() {
  printf '%s\n' "$services" | grep -qx "$1"
}

# browser-cdp runs in the browser's network, browser-home-proxy in browser-home's. When
# `up` recreates the owner and leaves them running, they stay in its old network, where
# nothing reaches them (the agent's "Connection refused" on Chrome's control port): they
# are recreated in the current one, as they are when not running.
rejoin_networks() {
  command -v docker >/dev/null 2>&1 || return 0
  for pair in browser-cdp:browser browser-home-proxy:browser-home; do
    service=${pair%%:*}
    owner=${pair#*:}
    has_service "$service" && has_service "$owner" || continue
    owner_id=$($compose ps -q "$owner" 2>/dev/null | head -n 1)
    [ -n "$owner_id" ] || continue
    owner_id=$(docker inspect --format '{{.Id}}' "$owner_id" 2>/dev/null) || continue
    id=$($compose ps -q --status running "$service" 2>/dev/null | head -n 1)
    mode=""
    if [ -n "$id" ]; then
      mode=$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$id" 2>/dev/null || true)
    fi
    if [ "$mode" != "container:$owner_id" ]; then
      echo "$service: not running in $owner's current network, recreated in it"
      $compose up -d --no-deps --force-recreate "$service"
    fi
  done
}

after_up() {
  rejoin_networks
  if has_service browser && [ -x scripts/browser-check.sh ]; then
    BROWSER_CHECK_COMPOSE="$compose" scripts/browser-check.sh
  fi
}

head=$(git rev-parse HEAD 2>/dev/null || true)
if ! has_service coder || [ -z "$head" ]; then
  # No coder in this stack (or no git history to compare with): nothing to keep running.
  $compose up -d --build
  after_up
  exit 0
fi
hash=$($compose config --hash coder | awk '{print $2}')
last_commit=""
last_hash=""
if [ -f "$STATE" ]; then
  read -r last_commit last_hash < "$STATE" || true
fi
changed=yes
if [ "${UPDATE_CODER:-auto}" != always ] && [ -n "$last_commit" ] \
  && git cat-file -e "$last_commit^{commit}" 2>/dev/null \
  && git diff --quiet "$last_commit" "$head" -- coder agents \
  && [ "$hash" = "$last_hash" ]; then
  changed=no
fi
if [ "$changed" = yes ]; then
  echo "coder: changed since it was last built, rebuilt with the rest (its sessions end)"
  $compose up -d --build
  printf '%s %s\n' "$head" "$hash" > "$STATE"
else
  echo "coder: unchanged, left running (its sessions keep going)"
  # shellcheck disable=SC2086  # one service per word
  $compose up -d --build $(printf '%s\n' "$services" | grep -vx coder)
fi
after_up
