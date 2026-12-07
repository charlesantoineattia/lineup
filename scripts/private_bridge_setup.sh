#!/bin/sh
# Sets up the private bridge on your own computer (docs/private-bridge.md): a token, and a
# service that keeps scripts/private_bridge.py running on the computer's tailnet address
# while you are logged in (a LaunchAgent on macOS, a systemd user unit on Linux). Run it on
# that computer, from the repository:
#   sh scripts/private_bridge_setup.sh shop.example,example.org   set up, or update the sites
#   sh scripts/private_bridge_setup.sh remove                      stop it and remove the service
# On Windows, see docs/private-bridge.md (Task Scheduler).
set -eu

# Named before the project was called Lineup; kept, so an update finds the service and
# the token it set up then.
NAME=intelligent-home-agent-private-bridge
CONFIG="$HOME/.config/intelligent-home-agent"
TOKEN_FILE="$CONFIG/private-bridge-token"
PORT="${PRIVATE_BRIDGE_PORT:-8931}"
REPO=$(cd "$(dirname "$0")/.." && pwd)
SYSTEM=$(uname -s)

case "$SYSTEM" in
  Darwin)
    PLIST="$HOME/Library/LaunchAgents/$NAME.plist"
    LOG="$HOME/Library/Logs/$NAME.log"
    ;;
  Linux)
    UNIT="$HOME/.config/systemd/user/$NAME.service"
    ;;
  *)
    echo "macOS or Linux only; on Windows see docs/private-bridge.md."
    exit 1
    ;;
esac

if [ "${1:-}" = remove ]; then
  if [ "$SYSTEM" = Darwin ]; then
    launchctl bootout "gui/$(id -u)/$NAME" 2>/dev/null || true
    rm -f "$PLIST"
  else
    systemctl --user disable --now "$NAME.service" 2>/dev/null || true
    rm -f "$UNIT"
    systemctl --user daemon-reload
  fi
  echo "Removed. The token stays in $TOKEN_FILE, the browser's profile in $CONFIG."
  exit 0
fi

SITES="${1:-}"
[ -n "$SITES" ] || { echo "usage: $0 site.example[,other.example] | remove"; exit 2; }

tailscale_cli=$(command -v tailscale || echo /Applications/Tailscale.app/Contents/MacOS/Tailscale)
address=$("$tailscale_cli" ip -4 2>/dev/null | head -n 1 || true)
[ -n "$address" ] || { echo "Tailscale is not connected on this computer."; exit 1; }
python=$(command -v python3) || { echo "python3 is missing."; exit 1; }
npx_path=$(command -v npx) || { echo "Node.js (npx) is missing: install Node.js first."; exit 1; }
npx_dir=$(dirname "$npx_path")

if [ ! -s "$TOKEN_FILE" ]; then
  mkdir -p "$CONFIG"
  (umask 077 && "$python" -c 'import secrets; print(secrets.token_hex(32))' > "$TOKEN_FILE")
  echo "New token in $TOKEN_FILE."
fi
chmod 600 "$TOKEN_FILE"

if [ "$SYSTEM" = Darwin ]; then
  mkdir -p "$(dirname "$PLIST")" "$(dirname "$LOG")"
  cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$NAME</string>
  <key>ProgramArguments</key>
  <array>
    <string>$python</string>
    <string>$REPO/scripts/private_bridge.py</string>
    <string>--host</string><string>$address</string>
    <string>--port</string><string>$PORT</string>
    <string>--sites</string><string>$SITES</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key><string>$npx_dir:/usr/bin:/bin:/usr/sbin:/sbin</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLIST
  launchctl bootout "gui/$(id -u)/$NAME" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
  where="log: $LOG"
else
  mkdir -p "$(dirname "$UNIT")"
  cat > "$UNIT" <<UNIT
[Unit]
Description=Private bridge for Lineup (docs/private-bridge.md)
After=network-online.target

[Service]
Environment=PATH=$npx_dir:/usr/bin:/bin
ExecStart=$python $REPO/scripts/private_bridge.py --host $address --port $PORT --sites $SITES
Restart=always
RestartSec=30

[Install]
WantedBy=default.target
UNIT
  systemctl --user daemon-reload
  systemctl --user enable --now "$NAME.service"
  where="log: journalctl --user -u $NAME"
fi

echo "Running on http://$address:$PORT/mcp for $SITES ($where)."
echo "On the agent's server, add to MCP_SERVERS in .env (the token is in $TOKEN_FILE):"
echo "  {\"name\":\"bridge\",\"label\":\"my computer's browser\",\"url\":\"http://$address:$PORT/mcp\",\"token\":\"<the token>\",\"proxy\":\"http://tailscale:1055\",\"writes\":\"confirm\"}"
