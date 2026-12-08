#!/bin/sh
# Shown at each login (deploy/install.sh copies it to /etc/update-motd.d/99-lineup).
if [ -x /usr/local/bin/lineup ] && ! /usr/local/bin/lineup configured 2>/dev/null; then
  printf '\n%s\n%s\n\n' "Lineup is installed but not set up yet. To finish:" "  sudo lineup setup"
fi
