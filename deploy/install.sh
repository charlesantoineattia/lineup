#!/bin/sh
# Installs Lineup on a new Debian or Ubuntu server: Docker, the code, the `lineup` command
# and a service that starts it at every boot. Run it as root, from a terminal or from a
# cloud config (deploy/cloud-init.yaml). docs/install.md says what it does, step by step.
#
#   curl -fsSL https://raw.githubusercontent.com/robinalexandre/lineup/main/deploy/install.sh | sudo sh
#
# Run again, it changes nothing that is there already. Settings, from the environment or
# from /etc/lineup/install.env (a cloud config writes that file):
#   LINEUP_DIR    where the code goes (/opt/lineup)
#   LINEUP_REPO   the repository to clone (the project's own)
#   LINEUP_REF    the branch or release tag to check out (main)
#   LINEUP_SWAP   the swap file made on a machine with less than 3.5 GB of memory and no
#                 swap, for the first build (2G; 0: none)
#   LINEUP_ADDRESS     the server's address for HTTPS, a name or an IP (its own public IPv4)
#   LINEUP_SETUP_HASH  the SHA-256 of a setup secret made in the user's browser (the site's
#                      cloud config); without it the server makes a code and shows it here
#   ACME_CA            another ACME directory than Let's Encrypt's (a test CA)
set -eu

say() { printf '%s\n' "lineup: $*"; }
fail() { printf '%s\n' "lineup: $*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || fail "run this as root (sudo sh install.sh)."
if [ -r /etc/lineup/install.env ]; then
  # Only the settings above, in a plain form: the file is the cloud config's.
  eval "$(grep -E '^(LINEUP_(DIR|REPO|REF|SWAP|ADDRESS|SETUP_HASH)|ACME_CA)=[A-Za-z0-9_./:@+-]*$' \
    /etc/lineup/install.env)"
fi
LINEUP_DIR=${LINEUP_DIR:-/opt/lineup}
LINEUP_REPO=${LINEUP_REPO:-https://github.com/robinalexandre/lineup.git}
LINEUP_REF=${LINEUP_REF:-main}
LINEUP_SWAP=${LINEUP_SWAP:-2G}
LINEUP_ADDRESS=${LINEUP_ADDRESS:-}
LINEUP_SETUP_HASH=${LINEUP_SETUP_HASH:-}
ACME_CA=${ACME_CA:-}
case "$LINEUP_SETUP_HASH" in
  "" | [0-9a-f]*) ;;
  *) fail "LINEUP_SETUP_HASH is a SHA-256 in hexadecimal" ;;
esac
[ -z "$LINEUP_SETUP_HASH" ] || [ "${#LINEUP_SETUP_HASH}" = 64 ] \
  || fail "LINEUP_SETUP_HASH is a SHA-256 in hexadecimal (64 characters)"

# shellcheck disable=SC1091
. /etc/os-release 2>/dev/null || fail "no /etc/os-release: this script knows Debian and Ubuntu."
case " ${ID:-} ${ID_LIKE:-} " in
  *" debian "* | *" ubuntu "*) ;;
  *) fail "this script knows Debian and Ubuntu; on ${PRETTY_NAME:-this system} follow docs/setup.md." ;;
esac

export DEBIAN_FRONTEND=noninteractive
missing=""
for tool in curl git; do
  command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
done
[ -e /etc/ssl/certs/ca-certificates.crt ] || missing="$missing ca-certificates"
command -v python3 >/dev/null 2>&1 || missing="$missing python3"
if [ -n "$missing" ]; then
  say "installing$missing"
  apt-get update -qq
  # shellcheck disable=SC2086
  apt-get install -y -qq $missing >/dev/null
fi

if ! docker compose version >/dev/null 2>&1; then
  say "installing Docker, from Docker's own script (get.docker.com)"
  # A directory of its own, never a fixed name in /tmp another user could make first.
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  curl -fsSL https://get.docker.com -o "$work/get-docker.sh"
  sh "$work/get-docker.sh" >/dev/null
  rm -rf "$work"
  trap - EXIT
fi
systemctl enable --now docker >/dev/null 2>&1 || true

memory_kb=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
if [ "$LINEUP_SWAP" != 0 ] && [ "$memory_kb" -lt 3500000 ] && [ -z "$(swapon --show=NAME --noheadings 2>/dev/null)" ] \
  && [ ! -e /swapfile ]; then
  say "adding a $LINEUP_SWAP swap file: the first build needs more memory than this server has"
  if fallocate -l "$LINEUP_SWAP" /swapfile 2>/dev/null && chmod 600 /swapfile && mkswap /swapfile >/dev/null \
    && swapon /swapfile 2>/dev/null; then
    echo "/swapfile none swap sw 0 0" >>/etc/fstab
  else
    swapoff /swapfile 2>/dev/null || true
    rm -f /swapfile
    say "no swap could be added here; the build may be slow or stop for lack of memory"
  fi
fi

if [ -d "$LINEUP_DIR/.git" ]; then
  say "the code is already in $LINEUP_DIR: kept as it is (lineup update fetches the new one)"
else
  say "fetching the code ($LINEUP_REF) into $LINEUP_DIR"
  mkdir -p "$(dirname "$LINEUP_DIR")"
  git clone --quiet --branch "$LINEUP_REF" "$LINEUP_REPO" "$LINEUP_DIR"
fi

if [ -z "$LINEUP_ADDRESS" ]; then
  # The address this server goes out with (no packet is sent to find it).
  LINEUP_ADDRESS=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
  case "$LINEUP_ADDRESS" in
    "") say "no address found: set LINEUP_ADDRESS in /etc/lineup/lineup.conf (a name or an IP)" ;;
    10.* | 192.168.* | 172.1[6-9].* | 172.2[0-9].* | 172.3[01].* | 100.6[4-9].* | 100.[7-9][0-9].* | 100.1[01][0-9].* | 100.12[0-7].*)
      say "this server's address, $LINEUP_ADDRESS, is private: no public certificate can name"
      say "it. Give a name pointing here instead: LINEUP_ADDRESS in /etc/lineup/lineup.conf." ;;
  esac
fi

mkdir -p /etc/lineup
umask 022
cat >/etc/lineup/lineup.conf <<EOF
# Written by deploy/install.sh: where Lineup is, read by the lineup command.
LINEUP_DIR=$LINEUP_DIR
LINEUP_ADDRESS=$LINEUP_ADDRESS
ACME_CA=$ACME_CA
EOF
ln -sf "$LINEUP_DIR/deploy/lineup" /usr/local/bin/lineup
for unit in lineup.service lineup-apply.path lineup-apply.service; do
  install -m 644 "$LINEUP_DIR/deploy/$unit" "/etc/systemd/system/$unit"
done
install -m 755 "$LINEUP_DIR/deploy/motd.sh" /etc/update-motd.d/99-lineup 2>/dev/null || true
systemctl daemon-reload
systemctl enable lineup.service >/dev/null 2>&1
systemctl enable --now lineup-apply.path >/dev/null 2>&1

if lineup configured; then
  say "already set up: starting it"
  systemctl start lineup.service
  lineup status
  exit 0
fi

say "installed. One step is left, the questions: a name, the AI model, where you live, how"
say "you talk to it. They write $LINEUP_DIR/.env, readable by root only."
if [ -n "$LINEUP_SETUP_HASH" ] && [ ! -e /var/lib/lineup/setup/drop/state.json ]; then
  # The secret stays in the user's browser; only its hash comes here, in root's folder,
  # which the page only reads (at its first start).
  install -d -m 755 /var/lib/lineup/setup
  install -d -m 750 -o root -g 10001 /var/lib/lineup/setup/status
  printf '%s\n' "$LINEUP_SETUP_HASH" >/var/lib/lineup/setup/status/given.sha256
  chmod 644 /var/lib/lineup/setup/status/given.sha256
fi
lineup setup
say "or answer them in this terminal instead:  sudo lineup setup --terminal"
