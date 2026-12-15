#!/bin/bash
# After a release: waits for GitHub Pages, then compares the live DMG and zip with the local ones, checks the catalog and
# runs the two previous releases' cores against the live catalog. Usage: scripts/verify-live.sh <version> [older versions...]
cd "$(dirname "$0")/.."
VER=${1:?usage: verify-live.sh <version> [older versions to test, default: none]}
shift
S=$(mktemp -d "${TMPDIR:-/tmp}/bunn-live.XXXXXX")
echo -n "waiting for Pages"
for i in $(seq 1 30); do
  curl -sfL https://gbvl1.github.io/bunnsuite/appcast.xml | grep -o 'shortVersionString>[^<]*' | head -1 | grep -q ">$VER\$" && break
  echo -n "."; sleep 10
done
echo
curl -sfL https://gbvl1.github.io/bunnsuite/appcast.xml | grep -o 'shortVersionString>[^<]*' | head -2
curl -sfL -o "$S/u.zip" "https://github.com/GBvL1/bunnsuite/releases/download/v$VER/Bunnsuite-$VER.zip" && cmp "$S/u.zip" ".build/update/Bunnsuite-$VER.zip" && echo "update zip identical"
curl -sfL -o "$S/r.dmg" "https://github.com/GBvL1/bunnsuite/releases/download/v$VER/Bunnsuite-$VER.dmg" && cmp "$S/r.dmg" "Bunnsuite-$VER.dmg" && echo "DMG identical"
curl -sfL https://gbvl1.github.io/bunnsuite/apps/apps.json | python3 -c "import json,sys; a=json.load(sys.stdin)['apps']; print(len(a),'catalog entries')"
for v in "$@"; do
  [ -f "Bunnsuite-$v.dmg" ] || { echo "no local Bunnsuite-$v.dmg, skipping"; continue; }
  hdiutil attach -nobrowse -readonly -mountpoint "$S/m$v" "Bunnsuite-$v.dmg" >/dev/null 2>&1
  ditto "$S/m$v/Bunnsuite.app" "$S/c$v.app"; hdiutil detach "$S/m$v" >/dev/null 2>&1
  mkdir -p "$S/x$v/MacOS"; cp "$S/c$v.app/Contents/MacOS/Bunnsuite" "$S/x$v/MacOS/"; ditto "$S/c$v.app/Contents/Frameworks" "$S/x$v/Frameworks"
  # Copied out of the bundle on purpose: run in place, the "tampered download is refused" test fails falsely.
  env BUNN_STANDARD_DIR="$S/c$v.app/Contents/Resources/Apps" BUNN_APPS_DIR="$S/sb$v/Apps" BUNN_CATALOG=https://gbvl1.github.io/bunnsuite/apps/apps.json \
    "$S/x$v/MacOS/Bunnsuite" --selftest 2>&1 | grep -E "e2e|FAIL"; echo "== core $v"
done
