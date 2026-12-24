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

# Now and then a slow Mac never gets as far as running the app once it is built.
# The first test starts with a picture, so its absence gives that away.
run() {
  local log pid built=0
  log=$(mktemp)
  rm -f "$shots/1_empty.png"
  flutter test -v --no-pub integration_test -d "$udid" --dart-define=SHOTS="$shots" \
    > >(tee "$log") 2>&1 &
  pid=$!
  while kill -0 $pid 2> /dev/null && [[ ! -e "$shots/1_empty.png" ]]; do
    sleep 2
    if ((built == 0)) && grep -q 'Xcode build done' "$log"; then
      built=$SECONDS
    elif ((built > 0 && SECONDS - built > 240)); then
      echo 'The app was built, but its tests did not start. What is running:'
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
