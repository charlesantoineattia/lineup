#!/bin/sh
# The HTTP proxy the filtering proxy hands BROWSER_HOME_SITES to (compose/browser-home.yml,
# docs/browser.md). It runs in browser-home's network, where Tailscale runs in kernel mode
# with the exit node, so a page's connections are opened by Linux's own TCP stack and leave
# through the exit node as plain packets: one path from this machine to the site.
#
# Its connections leave from the node's Tailscale address and from nothing else: without
# Tailscale (not started, idle, stopped) there is no such address, the proxy doesn't
# start or can't connect, and those sites fail instead of going out from this machine's.
set -eu

LISTEN="${PROXY_LISTEN:-10.89.44.40}"
PORT="${PROXY_PORT:-1055}"
ALLOW="${PROXY_ALLOW:-10.89.44.0/24}"
CONF="${PROXY_CONF:-/etc/tinyproxy/home.conf}"
USER_NAME="${PROXY_USER:-tinyproxy}"
GUARD=home-proxy-guard
# Every private, local or shared range, the stack's own networks (10.89.0.0/16) among them.
PRIVATE_V4="0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/3"
PRIVATE_V6="::/128 ::1/128 fc00::/7 fe80::/10 ff00::/8"

tailscale_ip() {
  ip -4 -o addr show dev tailscale0 2>/dev/null | awk '{ split($4, a, "/"); print a[1]; exit }'
}

# The proxy's own new connections to a private address are refused in browser-home's
# network, on the address it connects to, after its own name lookup: the filtering proxy's
# checks are on its side, and the agent reaches this proxy directly. Only Docker's DNS
# (127.0.0.11) stays reachable. Without these rules the proxy doesn't start.
guard() {
  tool=$1
  shift
  "$tool" -w -N "$GUARD" 2>/dev/null || "$tool" -w -F "$GUARD" || return 1
  if [ "$tool" = iptables ]; then
    "$tool" -w -A "$GUARD" -d 127.0.0.11/32 -j RETURN || return 1
  fi
  for net in "$@"; do
    "$tool" -w -A "$GUARD" -d "$net" -j REJECT || return 1
  done
  set -- OUTPUT -m owner --uid-owner "$USER_NAME" -m conntrack --ctstate NEW -j "$GUARD"
  "$tool" -w -C "$@" 2>/dev/null || "$tool" -w -I "$@" || return 1
}

# shellcheck disable=SC2086 # the ranges are split on purpose
if ! guard iptables $PRIVATE_V4; then
  echo "browser-home-proxy: can't refuse private addresses (iptables); not starting."
  exit 1
fi
# shellcheck disable=SC2086
if ! guard ip6tables $PRIVATE_V6; then
  # Its connections leave from Tailscale's IPv4 address only: no IPv6 here is no way out.
  if [ -s /proc/net/if_inet6 ]; then
    echo "browser-home-proxy: can't refuse private addresses (ip6tables); not starting."
    exit 1
  fi
fi

echo "browser-home-proxy: waiting for Tailscale (tailscale0) in browser-home's network."
until address=$(tailscale_ip) && [ -n "$address" ]; do
  sleep 5
done

printf '%s\n' \
  "User $USER_NAME" \
  "Group $USER_NAME" \
  "Port $PORT" \
  "Listen $LISTEN" \
  "Bind $address" \
  "Allow $ALLOW" \
  "Timeout 600" \
  "MaxClients 100" \
  "DisableViaHeader Yes" \
  "ConnectPort 443" \
  "ConnectPort 80" \
  "LogLevel Warning" > "$CONF"
echo "browser-home-proxy: listening on $LISTEN:$PORT, leaving from $address."
tinyproxy -d -c "$CONF" &
proxy=$!
trap 'kill "$proxy" 2>/dev/null; exit 0' TERM INT
# When browser-home restarts, its network is a new one and this container is left in the
# old: once the address is gone, it waits for browser-home to come back, then exits, and
# Docker starts it again in the new network. Exiting at once would have Docker start it
# while browser-home is still down, which fails for good (exit 127, "not found").
while kill -0 "$proxy" 2>/dev/null; do
  sleep "${PROXY_WATCH_SECONDS:-15}" &
  wait $! || true
  if [ "$(tailscale_ip)" != "$address" ]; then
    delay="${PROXY_RESTART_SECONDS:-30}"
    echo "browser-home-proxy: Tailscale's address changed or went away; starting again in ${delay}s."
    kill "$proxy" 2>/dev/null || true
    sleep "$delay" &
    wait $! || true
    exit 1
  fi
done
exit 1
