#!/bin/sh
# The App Store screenshots of Lineup, on sample data (the mock of ARCHITECTURE §9.2), with no
# hub and no tap: an iPhone 6.9" simulator for iOS, the Mac snapshot tests for macOS.
#
#   sh apple/AppStore/screenshots.sh [output folder]     # default apple/build/appstore-screenshots
#
# Needs Xcode (DEVELOPER_DIR, default /Applications/Xcode.app/Contents/Developer), xcodegen,
# python3, and an iOS runtime with the "iPhone 18 Pro Max" device type (LINEUP_SHOT_DEVICE to
# change it). The simulator is created for the run and deleted after it. Runs headless: the
# Mac pictures come from the app's own windows (ARCHITECTURE §9.4), no screen recording.
# The bundle id is read from the app just built, so a build with its own identity
# (Config/Signing.xcconfig) works the same.
# What App Store Connect takes: iPhone 6.9" 1320 x 2868 (or 1290 x 2796) portrait, Mac
# 2560 x 1600; the script prints each picture's size.
# LINEUP_SHOT_LANGUAGE=en (or fr, es, zh-Hans…) takes them in that language, when the app
# speaks it; unset, the app's own default.
set -eu

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
apple="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$apple/build/appstore-screenshots}"
device_type="${LINEUP_SHOT_DEVICE:-iPhone 18 Pro Max}"
dd="$apple/build/DerivedData"
language="${LINEUP_SHOT_LANGUAGE:-}"
launch_language=""
test_language=""
if [ -n "$language" ]; then
  launch_language="-AppleLanguages ($language)"
  test_language="-testLanguage $language"
fi
mkdir -p "$out/iphone-6.9" "$out/mac"
cd "$apple"

xcodegen generate --quiet

# --- iPhone ------------------------------------------------------------------------------
runtime=$(xcrun simctl list runtimes | awk '/^iOS/ && !/unavailable/ {id=$NF} END {print id}')
[ -n "$runtime" ] || { echo "no iOS simulator runtime installed" >&2; exit 1; }
xcodebuild -project Lineup.xcodeproj -scheme Lineup-iOS -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$dd" CODE_SIGNING_ALLOWED=NO build -quiet
app="$dd/Build/Products/Debug-iphonesimulator/Lineup.app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")

sim=$(xcrun simctl create "lineup-appstore-$$" "$device_type" "$runtime")
cleanup() { xcrun simctl shutdown "$sim" >/dev/null 2>&1 || true; xcrun simctl delete "$sim" >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM
xcrun simctl boot "$sim"
xcrun simctl bootstatus "$sim" -b >/dev/null 2>&1 || true
xcrun simctl status_bar "$sim" override --time 9:41 --dataNetwork wifi --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl ui "$sim" appearance light
xcrun simctl install "$sim" "$app"

# name, then the launch arguments that open the screen (ARCHITECTURE §9.2).
shoot() {
  name=$1
  shift
  xcrun simctl terminate "$sim" "$bundle" >/dev/null 2>&1 || true
  # shellcheck disable=SC2086 # two words, or none
  xcrun simctl launch "$sim" "$bundle" -HubMock 1 -HubMockClock fixed $launch_language "$@" >/dev/null
  sleep 6
  xcrun simctl io "$sim" screenshot --type=png "$out/iphone-6.9/$name.png" >/dev/null 2>&1
  echo "iphone-6.9/$name.png $(sips -g pixelWidth -g pixelHeight "$out/iphone-6.9/$name.png" | awk '/pixel/ {printf "%s ", $2}')"
}
shoot 01-today -HubTab today
shoot 02-pull-request -HubRoute hub://pr/widgets-412-117f2240
shoot 03-pro -HubTab pro
shoot 04-perso -HubTab perso
shoot 05-meals -HubFeature meals
shoot 06-knowledge -HubFeature knowledge
shoot 07-places -HubTab places

# --- Mac ---------------------------------------------------------------------------------
results="$apple/build/appstore-mac.xcresult"
attachments="$apple/build/appstore-mac-attachments"
rm -rf "$results" "$attachments"
# shellcheck disable=SC2086 # two words, or none
xcodebuild -project Lineup.xcodeproj -scheme Lineup-macOS-Snapshots -destination 'platform=macOS' \
  -derivedDataPath "$dd" -resultBundlePath "$results" $test_language \
  -only-testing:MacSnapshots/ShellSnapshots/testSidebarPlaces \
  -only-testing:MacSnapshots/ShellSnapshots/testDeepLinkLandsUnderItsList test -quiet
xcrun xcresulttool export attachments --path "$results" --output-path "$attachments" >/dev/null
python3 "$apple/AppStore/pick_mac_shots.py" "$attachments" "$out/mac"
for file in "$out"/mac/*.png; do
  echo "mac/$(basename "$file") $(sips -g pixelWidth -g pixelHeight "$file" | awk '/pixel/ {printf "%s ", $2}')"
done
echo "Screenshots in $out"
