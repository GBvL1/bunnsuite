#!/bin/zsh
# Plays both partners against the live server. Usage: tests/e2e.sh some.jpg
set -e; cd "${0:A:h}/../.."
mkdir -p .build
swiftc -parse-as-library -swift-version 5 PictureSwap/tests/e2e.swift Sources/Shared/PictureSwapCore.swift Sources/Shared/WidgetFeed.swift -o .build/e2e 2>&1 | grep error: || true
.build/e2e "${1:?usage: PictureSwap/tests/e2e.sh <some.jpg>}"
