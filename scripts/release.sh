#!/bin/bash
# The whole release flow in one place. Only run it when the user has said to release.
#   scripts/release.sh <version> "<notes>" [--yes]
# Without --yes it only prints what it would do. It never runs by itself: CLAUDE.md says to ask the user first.
set -e
cd "$(dirname "$0")/.."
VER=${1:?usage: release.sh <version> "<notes>" [--yes]}
NOTES=${2:?release notes needed}
if [ "$3" != "--yes" ]; then
  echo "Dry run. With --yes this would: set VERSION=$VER, clean-build the DMG, run check.sh full, commit,"
  echo "publish the store catalog, write the appcast, push gh-pages and suite, merge suite into main (no-ff) and push,"
  echo "and create the GitHub release v$VER with Bunnsuite-$VER.dmg and the update zip."
  exit 0
fi
[ "$(git branch --show-current)" = "suite" ] || { echo "release.sh: run it on the suite branch"; exit 1; }
git diff --quiet || { echo "release.sh: commit or stash your changes first"; exit 1; }
sed -i '' "s/^VERSION=.*/VERSION=$VER/" scripts/bundle.sh
BUNN_CLEAN=1 sh scripts/dmg.sh 2>&1 | grep -E "error:|created"
bash scripts/check.sh full
git add -A; git commit -q -m "Version $VER

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
sh scripts/publish-apps.sh | tail -1
sh scripts/appcast.sh "$NOTES" | tail -2
git -C .build/pages add -A; git -C .build/pages commit -q -m "Bunnsuite $VER"; git -C .build/pages push origin gh-pages
git push origin suite
git checkout -q main; git merge --no-ff suite -m "Merge suite: $VER

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"; git push origin main
printf '%s\n' "$NOTES" > "${TMPDIR:-/tmp}/bunn-notes-$VER.md"
gh release create "v$VER" -R GBvL1/bunnsuite --target main -t "Bunnsuite $VER" -F "${TMPDIR:-/tmp}/bunn-notes-$VER.md" "Bunnsuite-$VER.dmg" ".build/update/Bunnsuite-$VER.zip"
git checkout -q suite
echo "Released $VER. Now run: scripts/verify-live.sh $VER"
