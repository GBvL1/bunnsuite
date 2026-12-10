#!/bin/zsh
set -e; cd "${0:A:h}/.."
swiftc -parse-as-library -swift-version 5 tests/e2e.swift Shared/Shared.swift -o build/e2e 2>&1 | grep error: || true
build/e2e "${1:?usage: tests/e2e.sh <some.jpg>}"
