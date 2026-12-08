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
set -eu

say() { printf '%s\n' "lineup: $*"; }
fail() { printf '%s\n' "lineup: $*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || fail "run this as root (sudo sh install.sh)."
if [ -r /etc/lineup/install.env ]; then
  # Only the settings above: the file is the cloud config's, written as root.
  eval "$(grep -E '^LINEUP_(DIR|REPO|REF|SWAP)=[A-Za-z0-9_./:@+-]*$' /etc/lineup/install.env)"
fi
LINEUP_DIR=${LINEUP_DIR:-/opt/lineup}
LINEUP_REPO=${LINEUP_REPO:-https://github.com/robinalexandre/lineup.git}
LINEUP_REF=${LINEUP_REF:-main}
LINEUP_SWAP=${LINEUP_SWAP:-2G}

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

mkdir -p /etc/lineup
umask 022
cat >/etc/lineup/lineup.conf <<EOF
# Written by deploy/install.sh: where Lineup is, read by the lineup command.
LINEUP_DIR=$LINEUP_DIR
EOF
ln -sf "$LINEUP_DIR/deploy/lineup" /usr/local/bin/lineup
install -m 644 "$LINEUP_DIR/deploy/lineup.service" /etc/systemd/system/lineup.service
install -m 755 "$LINEUP_DIR/deploy/motd.sh" /etc/update-motd.d/99-lineup 2>/dev/null || true
systemctl daemon-reload
systemctl enable lineup.service >/dev/null 2>&1

if lineup configured; then
  say "already set up: starting it"
  systemctl start lineup.service
  lineup status
  exit 0
fi

say "installed. One step is left, the questions: a name, the AI model, where you live, how"
say "you talk to it. They write $LINEUP_DIR/.env, readable by root only."
if [ -t 1 ] && { : </dev/tty; } 2>/dev/null; then
  say "starting them now (Ctrl-C to stop; sudo lineup setup asks them again)"
  exec lineup setup </dev/tty
fi
say "log in to this server and run:  sudo lineup setup"
