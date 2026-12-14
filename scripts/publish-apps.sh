#!/bin/sh
# Adds the apps built by the last scripts/bundle.sh (.build/apps) to the store catalog on the gh-pages branch,
# served at https://gbvl1.github.io/bunnsuite/apps/apps.json. Never deletes: older entries and zips stay, so a Mac still on
# an older Bunnsuite keeps getting the app built for it. Commits locally; push with: git -C .build/pages push origin gh-pages
set -e
cd "$(dirname "$0")/.."
[ -f .build/apps/apps.json ] || { echo "Run scripts/bundle.sh (or dmg.sh) first."; exit 1; }
PAGES=.build/pages
if [ ! -d "$PAGES/.git" ] && [ ! -f "$PAGES/.git" ]; then
  git fetch origin gh-pages 2>/dev/null || true
  if git show-ref --verify --quiet refs/remotes/origin/gh-pages; then
    git worktree add -B gh-pages "$PAGES" origin/gh-pages
  elif git show-ref --verify --quiet refs/heads/gh-pages; then
    git worktree add "$PAGES" gh-pages
  else
    git worktree add --orphan -b gh-pages "$PAGES"
  fi
fi
mkdir -p "$PAGES/apps"
touch "$PAGES/.nojekyll"
cp .build/apps/*.zip "$PAGES/apps/"
python3 - "$PAGES/apps/apps.json" .build/apps/apps.json <<'PY'
import json, os, sys
dest, new = sys.argv[1], json.load(open(sys.argv[2]))
old = json.load(open(dest)) if os.path.exists(dest) else {"apps": []}
key = lambda a: (a["id"], a["coreBuild"], a["version"])
fresh = {key(a) for a in new["apps"]}
apps = [a for a in old["apps"] if key(a) not in fresh] + new["apps"]
json.dump({"schema": 1, "apps": sorted(apps, key=lambda a: (a["id"], a["coreBuild"], a["version"]))}, open(dest, "w"), indent=1)
print(f"catalog: {len(apps)} entries ({len(new['apps'])} new or replaced)")
PY
git -C "$PAGES" add -A
git -C "$PAGES" commit -q -m "Store: apps built for SDK $(cat .build/sdk-version.txt)" && echo "Committed on gh-pages. Push: git -C $PAGES push origin gh-pages" || echo "Nothing new to publish."
