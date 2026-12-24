#!/bin/bash
# Checks in a built archive what the App Store checks first:
# .github/check_archive.sh build/ios/archive/Runner.xcarchive
set -euo pipefail
cd "$(dirname "$0")/.."
app="$1/Products/Applications/Runner.app"
failed=0

value() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Info.plist" 2>&1 || true; }
check() { # name, actual, expected
  if [[ "$2" == "$3" ]]; then
    echo "ok   $1: $2"
  else
    echo "::error::$1 is '$2', expected '$3'"
    failed=1
  fi
}

version=$(sed -n 's/^version: *//p' pubspec.yaml)
check 'Version' "$(value CFBundleShortVersionString)" "${version%+*}"
check 'Build number' "$(value CFBundleVersion)" "${version#*+}"
check 'Oldest iOS' "$(value MinimumOSVersion)" 15.0
check 'Device families (1 is iPhone)' "$(value UIDeviceFamily | tr -d ' \n')" 'Array{1}'
check 'Uses non-exempt encryption' "$(value ITSAppUsesNonExemptEncryption)" false
check 'Architectures' "$(lipo -archs "$app/Runner")" arm64
echo "Built with $(value DTXcode) and SDK $(value DTSDKName), bundle id $(value CFBundleIdentifier)"

check 'App privacy manifest' \
  "$(plutil -extract NSPrivacyAccessedAPITypes.0.NSPrivacyAccessedAPITypeReasons.0 raw "$app/PrivacyInfo.xcprivacy" 2>&1)" CA92.1
echo 'Privacy manifests:'
find "$app" -name '*.xcprivacy' | sort | while read -r f; do
  plutil -lint -s "$f"
  echo "  ${f#"$app"/}: $(plutil -extract NSPrivacyAccessedAPITypes json -o - "$f" 2>/dev/null || echo none)"
  [[ $(plutil -extract NSPrivacyTracking raw "$f") == false ]]
done
# Every plugin that ships one must have it in the app.
while read -r name path; do
  find "$path" \( -path '*/ios/*' -o -path '*/darwin/*' \) -name '*.xcprivacy' |
    grep -q . || continue
  check "Privacy manifest of $name" \
    "$(find "$app" -path "*$name*" -name '*.xcprivacy' | grep -q . && echo found || echo missing)" found
done < <(jq -r '.plugins.ios[] | select(.dev_dependency | not) | "\(.name) \(.path)"' .flutter-plugins-dependencies)
du -sh "$app"
exit $failed
