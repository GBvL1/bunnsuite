#!/bin/sh
# Keeps BunnSDK's public API stable. Compares the interface just built (.build/mod-arm64/BunnSDK.swiftinterface) with the
# committed baseline sdk/BunnSDK-<major>.swiftinterface: every declaration in the baseline must still be there. Additions are
# fine (bump the minor in Sources/SDK/Bunn.swift's sdkVersion); anything removed or changed needs a new major, which means
# every app must be rebuilt and republished. `scripts/abi-guard.sh --update` rewrites the baseline after you meant to add things.
set -e
cd "$(dirname "$0")/.."
NEW=.build/mod-arm64/BunnSDK.swiftinterface
[ -f "$NEW" ] || { echo "abi-guard: build first (scripts/bundle.sh)"; exit 1; }
MAJOR=$(sed -n 's/.*sdkVersion = "\([0-9]*\)\..*/\1/p' Sources/SDK/Bunn.swift)
BASE="sdk/BunnSDK-$MAJOR.swiftinterface"
# Declarations only: no comments, no compiler flags, no indentation.
norm() { grep -v '^ *//' "$1" | sed 's/^ *//' | grep -v '^$' | sort -u; }
mkdir -p sdk
if [ "$1" = "--update" ] || [ ! -f "$BASE" ]; then
  grep -v '^ *//' "$NEW" > "$BASE"
  echo "abi-guard: wrote baseline $BASE"
  exit 0
fi
norm "$BASE" > .build/abi-base.txt
norm "$NEW" > .build/abi-new.txt
GONE=$(comm -23 .build/abi-base.txt .build/abi-new.txt)
if [ -n "$GONE" ]; then
  echo "abi-guard: BunnSDK $MAJOR.x lost or changed these declarations (apps built before would break):"
  echo "$GONE" | head -30
  echo "Restore them, or bump the SDK major and rebuild every app."
  exit 1
fi
echo "abi-guard: BunnSDK $MAJOR.x is compatible with its baseline."
