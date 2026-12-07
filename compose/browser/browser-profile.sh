#!/bin/sh
# Run by the linuxserver image at start, after its own setup, before Chrome starts
# (compose/browser.yml).
#
# Google Chrome refuses its debugging port, the agent's only way in, on its default profile
# folder (~/.config/google-chrome, Chrome 136 and later), so its profile lives in
# ~/chrome-profile (CHROME_CLI's --user-data-dir). Earlier versions of this stack ran
# Chromium, which kept it in ~/.config/chromium, both in the browser_profile volume. Both
# lock their cookies and saved passwords with the same key (--password-store=basic, set by
# both images), so Chrome reads Chromium's profile as it is: it is copied once, the first
# time Chrome's is missing, and Chromium's stays untouched beside it, to go back to. A
# profile Chrome already used in its default folder is the newer one and is taken first.
#
# The image only writes its start command (autostart) when there is none, so the one left
# by another image (Chromium's calls a launcher Chrome's image doesn't have) is replaced by
# the running image's own.
set -eu

HOME_DIR="${BROWSER_HOME:-/config}"
AUTOSTART="${BROWSER_AUTOSTART:-/defaults/autostart_wayland}"
NEW="$HOME_DIR/chrome-profile"

for OLD in "$HOME_DIR/.config/google-chrome" "$HOME_DIR/.config/chromium"; do
  if [ -d "$OLD" ] && [ ! -e "$NEW" ]; then
    rm -rf "$NEW.copying"
    cp -a "$OLD" "$NEW.copying"
    mv "$NEW.copying" "$NEW"
    echo "[browser-profile] profile copied from $OLD for Chrome; $OLD is left as it was"
  fi
done

# A lock left by a container that is gone names another host: Chrome would refuse the
# profile as one in use on another computer.
if [ -d "$NEW" ]; then
  rm -f "$NEW"/Singleton*
fi

START="$HOME_DIR/.config/labwc/autostart"
if [ -f "$START" ] && [ -f "$AUTOSTART" ] && ! cmp -s "$AUTOSTART" "$START"; then
  cp "$AUTOSTART" "$START"
  echo "[browser-profile] start command set to Chrome's"
  # As the image leaves it with RESTART_APP: its watchdog runs it, the user can't change it.
  if [ "$(id -u)" = 0 ]; then
    chown root:abc "$START"
  fi
  chmod 550 "$START"
fi
