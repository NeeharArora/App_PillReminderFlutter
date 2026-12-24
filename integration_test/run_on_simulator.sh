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

# GitHub's Macs now and then stall, at the start of the app or halfway. Once the
# app is built, no step is silent for long, so five quiet minutes give it away.
run() {
  local log pid size last=0 since=$SECONDS
  log=$(mktemp)
  flutter test --no-pub integration_test -d "$udid" \
    --dart-define=SHOTS="$shots" > >(tee "$log") 2>&1 &
  pid=$!
  while kill -0 $pid 2> /dev/null; do
    sleep 2
    size=$(wc -c < "$log")
    if ((size != last)) || ! grep -q 'Xcode build done' "$log"; then
      last=$size
      since=$SECONDS
    elif ((SECONDS - since > 300)); then
      echo 'Nothing has happened for five minutes. What is running:'
      ps -axo etime,command | grep -E '[s]imctl|[R]unner.app' | cut -c 1-300 || true
      pkill -P $pid || true
      kill $pid || true
      return 75
    fi
  done
  wait $pid
}

result=0
run || result=$?
if ((result == 75)); then
  echo 'Restarting the simulator and trying once more.'
  xcrun simctl shutdown "$udid" || true
  xcrun simctl bootstatus "$udid" -b | tail -1
  result=0
  run || result=$?
fi
exit $result
