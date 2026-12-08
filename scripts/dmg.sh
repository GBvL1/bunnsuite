#!/bin/sh
# Builds Bunnweather-<version>.dmg for distribution.
set -e
cd "$(dirname "$0")/.."
./scripts/bundle.sh
VERSION=$(sed -n 's/^VERSION=//p' scripts/bundle.sh)
rm -rf .build/dmg
mkdir -p .build/dmg
cp -R Bunnweather.app .build/dmg/
ln -s /Applications .build/dmg/Applications
hdiutil create -ov -volname Bunnweather -srcfolder .build/dmg -format UDZO "Bunnweather-$VERSION.dmg"
