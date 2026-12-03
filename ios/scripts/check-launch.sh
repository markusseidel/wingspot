#!/bin/bash
# Starts the built app in the iOS Simulator and fails if it stops within a few seconds (#468).
# A launch crash (#466: a missing SwiftUI environment object) passed the unit tests and the build; only starting the app shows it.
# The first screen is enough, so no sign-in or backend is needed.
#
# Usage: ios/scripts/check-launch.sh <derivedDataPath>      (the one the app was built into)
# SIMULATOR_UDID picks a simulator; without it the first available iPhone with iOS 18 or newer is used.
set -euo pipefail

derived="${1:?usage: check-launch.sh <derivedDataPath>}"
bundle_id="site.wingspot.ios"
wait_seconds="${WAIT_SECONDS:-15}"
shots="${SCREENSHOT_DIR:-$derived/launch-check}"
mkdir -p "$shots"

app=$(find "$derived/Build/Products" -name "Wingspot.app" -path "*iphonesimulator*" -type d | head -1)
[ -n "$app" ] || { echo "::error::No built Wingspot.app under $derived"; exit 1; }

udid="${SIMULATOR_UDID:-}"
if [ -z "$udid" ]; then
  udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
data = json.load(sys.stdin)["devices"]
for runtime, devices in sorted(data.items(), reverse=True):
    if "iOS" not in runtime:
        continue
    version = runtime.rsplit("iOS-", 1)[-1].split("-")
    if not version[0].isdigit() or int(version[0]) < 18:
        continue
    for device in devices:
        if device["name"].startswith("iPhone") and device["isAvailable"]:
            print(device["udid"])
            sys.exit(0)
')
fi
[ -n "$udid" ] || { echo "::error::No available iPhone simulator with iOS 18 or newer"; exit 1; }
echo "Simulator: $udid"

xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl terminate "$udid" "$bundle_id" 2>/dev/null || true
xcrun simctl install "$udid" "$app"

output=$(xcrun simctl launch "$udid" "$bundle_id")
echo "$output"
pid=$(echo "$output" | sed -n "s/^${bundle_id}: \([0-9]*\)$/\1/p")
[ -n "$pid" ] || { echo "::error::The app did not start: $output"; exit 1; }

sleep "$wait_seconds"
xcrun simctl io "$udid" screenshot "$shots/first-screen.png" >/dev/null 2>&1 || true

if kill -0 "$pid" 2>/dev/null; then
  echo "The app is still running after ${wait_seconds} seconds."
else
  echo "::error::The app stopped within ${wait_seconds} seconds of starting. A launch crash? Look at the screenshot and the crash report."
  exit 1
fi
