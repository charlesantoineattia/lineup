#!/bin/sh
# The browser-cdp relay (docs/browser.md): Chrome's control port, which only listens on
# localhost, relayed on the browser's internal address, where only the agent may connect.
#
# It runs in the browser container's network. When the browser restarts, its network is a
# new one and this container is left in the old, where the relay no longer reaches Chrome
# nor the agent: once the browser's address is gone, it waits for the browser to come back,
# then exits, and Docker starts it again in the new network. Exiting at once would have
# Docker start it while the browser is still down, which fails for good (exit 127).
set -eu

LISTEN="${CDP_LISTEN:-10.89.42.10}"
PORT="${CDP_PORT:-9223}"
ALLOW="${CDP_ALLOW:-10.89.42.20/32}"
TARGET="${CDP_TARGET:-127.0.0.1:9222}"
WATCH="${CDP_WATCH_SECONDS:-10}"
DELAY="${CDP_RESTART_SECONDS:-30}"

has_address() {
  ip -4 addr show 2>/dev/null | grep -q "inet $LISTEN/"
}

leave() {
  echo "browser-cdp: $1; starting again in ${DELAY}s, in the browser's network."
  sleep "$DELAY" &
  wait $! || true
  exit 1
}

relay=""
trap '[ -n "$relay" ] && kill "$relay" 2>/dev/null; exit 0' TERM INT
has_address || leave "the browser's address ($LISTEN) is not in this network"
socat "TCP-LISTEN:$PORT,fork,reuseaddr,bind=$LISTEN,range=$ALLOW" "TCP:$TARGET" &
relay=$!
echo "browser-cdp: relaying $LISTEN:$PORT to $TARGET for $ALLOW."
while kill -0 "$relay" 2>/dev/null; do
  sleep "$WATCH" &
  wait $! || true
  if ! has_address; then
    kill "$relay" 2>/dev/null || true
    leave "the browser restarted and its network is a new one"
  fi
done
leave "the relay stopped"
