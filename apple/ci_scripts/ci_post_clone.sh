#!/bin/sh
# Xcode Cloud runs this right after the clone, before it looks for the project and its schemes.
# Lineup.xcodeproj is never committed (XcodeGen makes it), so it is made here, signed with the
# team, with the package pins HubKit already commits (Xcode Cloud resolves nothing by itself).
# The workflow's environment variables give the team (LINEUP_TEAM_ID, required) and, when the
# build is not the generic org.example one, LINEUP_BUNDLE_ID, LINEUP_APP_GROUP and
# LINEUP_LINK_HOST (which turns universal links on).
set -eu

team="${LINEUP_TEAM_ID:?set LINEUP_TEAM_ID in the Xcode Cloud workflow environment}"

cd "${CI_PRIMARY_REPOSITORY_PATH:?}/apple"

command -v xcodegen >/dev/null 2>&1 || brew install xcodegen

{
  printf '%s\n' \
    "DEVELOPMENT_TEAM = $team" \
    'CODE_SIGN_STYLE = Automatic' \
    'CODE_SIGN_IDENTITY = Apple Development' \
    'LINEUP_SIGNED = YES'
  if [ -n "${LINEUP_BUNDLE_ID:-}" ]; then printf 'LINEUP_BUNDLE_ID = %s\n' "$LINEUP_BUNDLE_ID"; fi
  if [ -n "${LINEUP_APP_GROUP:-}" ]; then printf 'LINEUP_APP_GROUP = %s\n' "$LINEUP_APP_GROUP"; fi
  if [ -n "${LINEUP_LINK_HOST:-}" ]; then
    printf 'LINEUP_LINK_HOST = %s\nLINEUP_UNIVERSAL_LINKS = YES\n' "$LINEUP_LINK_HOST"
  fi
} > Config/Signing.xcconfig

xcodegen generate

pins=Lineup.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
mkdir -p "$pins"
cp Packages/HubKit/Package.resolved "$pins/Package.resolved"
