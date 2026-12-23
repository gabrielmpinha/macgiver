#!/usr/bin/env bash
# Runs the built tests once per app language.
# Usage: scripts/test-languages.sh <derived-data-path>
# Build first with `xcodebuild build-for-testing` and the same path.
set -euo pipefail

derived_data="${1:?Usage: test-languages.sh <derived-data-path>}"
cd "$(dirname "$0")/.."

for locale in en_US pt_BR es_ES; do
  echo "== ${locale} =="
  # xcodebuild ignores -testLanguage when given an .xctestrun file, so use the
  # scheme and let a test confirm which language is active.
  TEST_RUNNER_EXPECTED_LANGUAGE="${locale%_*}" xcodebuild \
    -project MacGiver.xcodeproj \
    -scheme MacGiver \
    -configuration Debug \
    -destination 'platform=macOS' \
    -derivedDataPath "$derived_data" \
    -testLanguage "${locale%_*}" \
    -testRegion "${locale#*_}" \
    test-without-building \
    CODE_SIGNING_ALLOWED=NO
done
