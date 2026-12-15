#!/bin/bash
# Checks. `scripts/check.sh` is the quick one for every change; `scripts/check.sh full` is for before a release.
#   quick: incremental bundle.sh + the self-test (unit and module tests).
#   full : quick, then the store end-to-end test, the signature check, abi-check.sh when the SDK changed since the last release tag,
#          and a reminder for the live sync test when the sync code changed.
set -e
cd "$(dirname "$0")/.."
T0=$(date +%s)
sh scripts/bundle.sh
.build/Bunnsuite --selftest 2>&1 | grep -v "^objc" | tail -2
echo "[time] quick check $(( $(date +%s) - T0 ))s"
[ "$1" = "full" ] || exit 0
TMP=$(mktemp -d "${TMPDIR:-/tmp}/bunn-check.XXXXXX")
BUNN_APPS_DIR="$TMP/Apps" BUNN_CATALOG="$PWD/.build/apps" .build/Bunnsuite --selftest 2>&1 | grep -E "e2e|FAIL" || true
codesign --verify --deep --strict Bunnsuite.app && echo "signature ok"
LAST=$(git describe --tags --abbrev=0 2>/dev/null || true)
if [ -z "$LAST" ] || ! git diff --quiet "$LAST" -- Sources/SDK sdk; then
  sh scripts/abi-check.sh 2>&1 | grep -v "^objc" | tail -2
else
  echo "abi-check skipped: the SDK is unchanged since $LAST"
fi
if [ -z "$LAST" ] || ! git diff --quiet "$LAST" -- Sources/Suite/Sync; then
  echo "NOTE: the sync code changed since $LAST. Run the live sync test (see docs/map.md, 'Test sync') before releasing."
fi
echo "[time] full check $(( $(date +%s) - T0 ))s"
