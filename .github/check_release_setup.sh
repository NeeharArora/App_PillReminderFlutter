#!/bin/bash
# Stops a release early, with a clear message, when something isn't set up.
# It never prints a secret.
set -euo pipefail
cd "$(dirname "$0")/.."
failed=0
problem() {
  echo "::error::$1 See docs/release.md."
  failed=1
}

for name in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_PRIVATE_KEY; do
  [[ -n "${!name:-}" ]] ||
    problem "The secret $name is missing from the app-store environment."
done
if [[ -n "${ASC_PRIVATE_KEY:-}" && "$ASC_PRIVATE_KEY" != *'BEGIN PRIVATE KEY'* ]]; then
  problem 'ASC_PRIVATE_KEY is not the whole content of the .p8 file.'
fi
if grep -q 'PRODUCT_BUNDLE_IDENTIFIER = com\.example\.' ios/Runner.xcodeproj/project.pbxproj; then
  problem 'The bundle id still starts with com.example.'
fi
exit $failed
