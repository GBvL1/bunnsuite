#!/bin/sh
# Builds the Sparkle update for the app that scripts/bundle.sh just built: zips Bunnsuite.app, signs the zip with the store key
# (Sparkle's EdDSA is plain Ed25519 over the file bytes, the same as apps.key) and adds an item to appcast.xml in the gh-pages
# worktree. Old items stay. The zip is uploaded to the GitHub release (the appcast points at it); the appcast is published with
# scripts/publish-apps.sh's gh-pages push.   Usage: scripts/appcast.sh ["release note"]   Env: APPCAST_URL_BASE, APPCAST_OUT
set -e
cd "$(dirname "$0")/.."
VERSION=$(sed -n 's/^VERSION=//p' scripts/bundle.sh)
BASE=${APPCAST_URL_BASE:-https://github.com/GBvL1/bunnsuite/releases/download/v$VERSION}
OUT=${APPCAST_OUT:-.build/pages/appcast.xml}
ZIP=".build/update/Bunnsuite-$VERSION.zip"
[ -d Bunnsuite.app ] || { echo "Run scripts/bundle.sh first."; exit 1; }
[ -x .build/sign ] || swiftc scripts/sign.swift -o .build/sign
mkdir -p .build/update "$(dirname "$OUT")"
rm -f "$ZIP"; ditto -c -k --sequesterRsrc --keepParent Bunnsuite.app "$ZIP"
SIG=$(.build/sign sign scripts/apps.key "" "$ZIP")
python3 - "$OUT" "$VERSION" "$BASE/Bunnsuite-$VERSION.zip" "$SIG" "$(stat -f%z "$ZIP")" "${1:-Bunnsuite $VERSION}" <<'PY'
import sys, re, os
out, ver, url, sig, size, note = sys.argv[1:]
item = f'''    <item>
      <title>Bunnsuite {ver}</title>
      <sparkle:version>{ver}</sparkle:version>
      <sparkle:shortVersionString>{ver}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description><![CDATA[{note}]]></description>
      <enclosure url="{url}" length="{size}" type="application/octet-stream" sparkle:edSignature="{sig}"/>
    </item>
'''
head = '''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Bunnsuite</title>
'''
old = open(out).read() if os.path.exists(out) else ""
items = re.findall(r'    <item>.*?</item>\n', old, re.S)
items = [i for i in items if f'<sparkle:version>{ver}</sparkle:version>' not in i]
open(out, "w").write(head + item + "".join(items) + "  </channel>\n</rss>\n")
print(f"appcast: {len(items) + 1} item(s) in {out}")
PY
echo "Zip for the release: $ZIP"
