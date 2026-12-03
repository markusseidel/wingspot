#!/bin/bash
# Starts the built app in the iOS Simulator and fails if it stops within a few seconds (#468).
# A launch crash (#466: a missing SwiftUI environment object) passed the unit tests and the build; only starting the app shows it.
# The first screen is enough, so no sign-in or backend is needed.
#
# Usage: ios/scripts/check-launch.sh boot                 starts a simulator and prints SIMULATOR_UDID=...
#                                                         (for the start of a job: booting takes minutes on a fresh machine,
#                                                         so it runs while the tests and the build do)
#        ios/scripts/check-launch.sh <derivedDataPath>    starts the app that was built into that path and checks it
# SIMULATOR_UDID picks a simulator; without it the first available iPhone with iOS 18 or newer is used.
set -euo pipefail

bundle_id="site.wingspot.ios"

pick_simulator() {
  if [ -n "${SIMULATOR_UDID:-}" ]; then echo "$SIMULATOR_UDID"; return; fi
  xcrun simctl list devices available -j | python3 -c '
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
'
}

if [ "${1:-}" = "boot" ]; then
  udid=$(pick_simulator)
  [ -n "$udid" ] || { echo "::error::No available iPhone simulator with iOS 18 or newer" >&2; exit 1; }
  # Returns at once; the simulator finishes booting by itself, and the run below waits for it.
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  echo "SIMULATOR_UDID=$udid"
  exit 0
fi

derived="${1:?usage: check-launch.sh boot | check-launch.sh <derivedDataPath>}"
wait_seconds="${WAIT_SECONDS:-15}"
shots="${SCREENSHOT_DIR:-$derived/launch-check}"
mkdir -p "$shots"

app=$(find "$derived/Build/Products" -name "Wingspot.app" -path "*iphonesimulator*" -type d | head -1)
[ -n "$app" ] || { echo "::error::No built Wingspot.app under $derived"; exit 1; }

udid=$(pick_simulator)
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
