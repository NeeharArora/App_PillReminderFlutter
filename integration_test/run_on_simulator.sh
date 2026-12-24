#!/bin/bash
# Runs the integration test on an iPhone simulator (needs a Mac with Xcode) and
# saves pictures of the screens: integration_test/run_on_simulator.sh [folder]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p "${1:-build/shots}"
shots=$(cd "${1:-build/shots}" && pwd)

# Not with "flutter test": on GitHub's Macs it often never notices that the app
# has started. The tests also run by themselves, and write to a file here.
# Built before the simulator starts, which keeps a small Mac busy for minutes.
FLUTTER_XCODE_ARCHS=$(uname -m) flutter build ios --simulator --debug --no-pub \
  -t integration_test/app_test.dart --dart-define=SHOTS="$shots"
app=build/ios/iphonesimulator/Runner.app
id=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")

# The plain iPhone on the newest iOS that is installed.
udid=$(xcrun simctl list devices available -j | jq -r '
  [.devices | to_entries | sort_by(.key)[] | select(.key | test("iOS")) | .value[]
   | select(.name | test("^iPhone [0-9]+$"))] | last | .udid')
xcrun simctl list devices available | grep -B 20 "$udid" | grep -E "^--|$udid"
xcrun simctl bootstatus "$udid" -b | tail -1
xcrun simctl status_bar "$udid" override --time 10:20 \
  --batteryState charged --batteryLevel 100
xcrun simctl install "$udid" "$app"

# Shows the log as it grows, and takes the pictures that the app asks for by
# creating a file. It can't take one of the whole screen itself.
run() {
  local log="$shots/log.txt" pid lines shown=0 since=$SECONDS request
  : > "$log"
  pid=$(xcrun simctl launch --terminate-running-process "$udid" "$id" |
    awk '{print $NF}')
  [[ -n "$pid" ]] || return 75
  while sleep 0.2; do
    for request in "$shots"/*.request; do
      [[ -e "$request" ]] || continue
      xcrun simctl io "$udid" screenshot "${request%.request}.png" 2> /dev/null ||
        true
      rm -f "${request:?}"
    done
    lines=$(wc -l < "$log")
    if ((lines > shown)); then
      sed -n "$((shown + 1)),${lines}p" "$log"
      shown=$lines
      since=$SECONDS
      grep -q 'All tests passed!$' "$log" && return 0
      grep -q 'Some tests failed\.$' "$log" && return 1
    elif ! kill -0 "$pid" 2> /dev/null; then
      echo 'The app has crashed.'
      return 1
    elif ((SECONDS - since > 300)); then
      echo 'Nothing has happened for five minutes.'
      return 75
    fi
  done
}

result=0
run || result=$?
if ((result == 75)); then
  echo 'Trying once more.'
  result=0
  run || result=$?
fi
xcrun simctl terminate "$udid" "$id" || true
exit $result
