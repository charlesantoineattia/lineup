#!/bin/sh
# Renew a drive's login in one command (docs/drives.md): an iCloud Drive every 30 days, or
# an OAuth drive whose token the service revoked. On the server, in the repository's folder:
#   scripts/drive-renew.sh icloud
# From your own computer, through SSH (the login questions come to your terminal, and the
# login is written only in the drive_config volume, never in a file elsewhere):
#   ssh -t <user>@<server> 'cd <repository folder> && scripts/drive-renew.sh icloud'
# It logs the remote in again (rclone asks for what it needs: a code, a browser token),
# checks that the drive answers, then restarts the drive sidecar so it reads the new login.
set -eu
[ $# -eq 1 ] || { echo "usage: $0 <remote name, as in DRIVES>" >&2; exit 1; }
remote=${1%:}
case "$remote" in
  "" | -* | *[!A-Za-z0-9_.@+-]*) echo "not a remote name: $1" >&2; exit 1 ;;
esac

docker compose run --rm -it --entrypoint rclone drive config reconnect "$remote:"
if ! docker compose run --rm -T --entrypoint rclone drive lsd "$remote:" >/dev/null; then
  echo "$remote: the drive still refuses the login, nothing restarted." >&2
  exit 1
fi
docker compose restart drive >/dev/null
echo "$remote: login renewed, the drive sidecar restarted."
