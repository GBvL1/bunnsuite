#!/bin/sh
# Fetches Sparkle (the in-app updater for Bunnsuite itself) once into .build/sparkle and .build/Sparkle.framework.
# The version and checksum are pinned: a different download is refused. Nothing big goes into git.
set -e
cd "$(dirname "$0")/.."
VER=2.11.0
SHA=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
if [ -f ".build/sparkle/.version-$VER" ] && [ -d .build/Sparkle.framework ]; then exit 0; fi
rm -rf .build/sparkle .build/Sparkle.framework; mkdir -p .build/sparkle
curl -fsSL -o .build/sparkle/Sparkle.tar.xz "https://github.com/sparkle-project/Sparkle/releases/download/$VER/Sparkle-$VER.tar.xz"
[ "$(shasum -a 256 .build/sparkle/Sparkle.tar.xz | cut -d' ' -f1)" = "$SHA" ] || { echo "sparkle.sh: checksum mismatch, refusing"; rm -rf .build/sparkle; exit 1; }
tar -xf .build/sparkle/Sparkle.tar.xz -C .build/sparkle Sparkle.framework
rm .build/sparkle/Sparkle.tar.xz
ditto .build/sparkle/Sparkle.framework .build/Sparkle.framework   # next to the dev build, so `.build/Bunnsuite` finds it
touch ".build/sparkle/.version-$VER"
echo "Sparkle $VER ready"
