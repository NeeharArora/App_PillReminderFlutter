#!/bin/bash
# Runs the integration test on an iPhone simulator (needs a Mac with Xcode) and
# saves pictures of the screens: integration_test/run_on_simulator.sh [folder]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p "${1:-build/shots}"
shots=$(cd "${1:-build/shots}" && pwd)

# The plain iPhone on the newest iOS that is installed.
udid=$(xcrun simctl list devices available -j | jq -r '
  [.devices | to_entries | sort_by(.key)[] | select(.key | test("iOS")) | .value[]
   | select(.name | test("^iPhone [0-9]+$"))] | last | .udid')
xcrun simctl list devices available | grep -B 20 "$udid" | grep -E "^--|$udid"
xcrun simctl boot "$udid" || true # it may be running already

# The test asks for a picture by creating a file. The app can't take one of the
# whole screen itself.
(
  shopt -s nullglob
  # Starting up goes on while the app is built.
  xcrun simctl bootstatus "$udid" | tail -1
  xcrun simctl status_bar "$udid" override --time 10:20 \
    --batteryState charged --batteryLevel 100 || true
  while sleep 0.2; do
    for request in "$shots"/*.request; do
      xcrun simctl io "$udid" screenshot "${request%.request}.png" || true
      rm -f "${request:?}"
    done
  done
) &
watcher=$!
trap 'kill $watcher' EXIT

flutter test integration_test -d "$udid" --dart-define=SHOTS="$shots"
