#!/bin/sh
# Run by the linuxserver image at start, after its own setup copied the Selkies page into
# the web root (compose/browser.yml): adds the phone helper
# (compose/browser/viewer/phone-helper.js) to that page. The dashboard's source folder gets
# it too, as the web root is copied again from it.
set -eu

SHARE="${SELKIES_SHARE:-/usr/share/selkies}"
SCRIPT="${VIEWER_SCRIPT:-/opt/agent/phone-helper.js}"
TAG='<script src="phone-helper.js"></script>'

for dir in "$SHARE/web" "$SHARE/selkies-dashboard"; do
  [ -f "$dir/index.html" ] || continue
  cp "$SCRIPT" "$dir/phone-helper.js"
  chmod 644 "$dir/phone-helper.js"
  if ! grep -q 'src="phone-helper.js"' "$dir/index.html"; then
    # First in <head>: it must run before the page's own scripts read the address. Written
    # back over the page rather than moved, so the page keeps its owner and mode.
    sed "s#<head>#<head>$TAG#" "$dir/index.html" > "$dir/index.html.tmp"
    cat "$dir/index.html.tmp" > "$dir/index.html"
    rm -f "$dir/index.html.tmp"
  fi
done
