#!/bin/sh
# Makes the assistant's name a synonym of the app's name for Siri (INAlternativeAppNames), when
# the build sets LINEUP_ASSISTANT_NAME: "Dis Siri, demande à <name>" then works like
# "Dis Siri, demande à Lineup" in every App Shortcut phrase. Apple only reads synonyms from the
# Info.plist, fixed at build time; without the setting the key is left out. Run by Xcode after
# the Info.plist is written and before the app is signed.
set -eu

plist="${TARGET_BUILD_DIR:?}/${INFOPLIST_PATH:?}"
name="${LINEUP_ASSISTANT_NAME:-}"
buddy=/usr/libexec/PlistBuddy

"$buddy" -c "Delete :INAlternativeAppNames" "$plist" >/dev/null 2>&1 || true
[ -n "$name" ] || exit 0

"$buddy" \
  -c "Add :INAlternativeAppNames array" \
  -c "Add :INAlternativeAppNames:0 dict" \
  -c "Add :INAlternativeAppNames:0:INAlternativeAppName string $name" \
  "$plist"
