#!/bin/sh
# Builds Bunnsuite-<version>.dmg for distribution.
set -e
cd "$(dirname "$0")/.."
./scripts/bundle.sh
VERSION=$(sed -n 's/^VERSION=//p' scripts/bundle.sh)
rm -rf .build/dmg
mkdir -p .build/dmg
cp -R Bunnsuite.app .build/dmg/
ln -s /Applications .build/dmg/Applications
hdiutil create -ov -volname Bunnsuite -srcfolder .build/dmg -format UDZO "Bunnsuite-$VERSION.dmg"
