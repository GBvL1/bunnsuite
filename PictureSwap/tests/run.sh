#!/bin/zsh
set -e; cd "${0:A:h}/.."
swiftc -parse-as-library -swift-version 5 tests/selfcheck.swift Shared/Shared.swift -o build/selfcheck && build/selfcheck
