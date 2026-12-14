#!/bin/sh
# Proves the point of BunnSDK: apps built earlier keep working after the core AND the SDK change underneath them.
# Takes the apps from the last scripts/bundle.sh, copies the repo, changes the SDK internals (a bigger stored property in
# BunnyView and Palette, a new public function) and the core, rebuilds only those two, then loads the OLD apps and runs
# their tests, which render SDK views across the library boundary. Takes about two minutes.
set -e
cd "$(dirname "$0")/.."
for id in commute pictureSwap clock planner weather; do [ -f ".build/stage-$id/module.dylib" ] || { echo "abi-check: run scripts/bundle.sh first"; exit 1; }; done
W=.build/abi; rm -rf "$W"; mkdir -p "$W/plugins" "$W/work"
for id in commute pictureSwap clock planner weather; do cp -R ".build/stage-$id" "$W/plugins/$id"; done
cp -R Sources scripts Widget sdk "$W/work/"
python3 - "$W/work" <<'PY'
import sys, re
w = sys.argv[1]
def sub(p, old, new):
    s = open(f"{w}/{p}").read(); assert old in s, (p, old); open(f"{w}/{p}", "w").write(s.replace(old, new, 1))
# SDK internals change: layouts of public structs grow, a new public API appears (minor bump territory).
sub("Sources/SDK/Bunnies/BunnyShape.swift", "    public var earDroop: Double = 0", "    var _abiProbe = [Double](repeating: 1, count: 64)\n    public var earDroop: Double = 0")
sub("Sources/SDK/Theme.swift", "    public var isLight: Bool", "    public var isLight: Bool\n    var _abiProbe: String = \"probe\"")
sub("Sources/SDK/Condition.swift", "public enum Condition", "public func abiProbeNewFunction() -> Int { 42 }\n\npublic enum Condition")
open(f"{w}/Sources/Suite/AbiProbe.swift", "w").write("import BunnSDK\nenum AbiProbe { static let value = abiProbeNewFunction() }\n")
PY
( cd "$W/work" && sh scripts/bundle.sh >/dev/null 2>&1 ) || { echo "abi-check: the modified copy failed to build"; exit 1; }
OUT=$(BUNN_PLUGINS="$PWD/$W/plugins" BUNN_STANDARD_DIR="$PWD/$W/plugins" "$W/work/.build/Bunnsuite" --selftest 2>&1 | tail -3)
echo "$OUT"
echo "$OUT" | grep -q "module tests: clock, commute, pictureSwap, planner, weather" && echo "$OUT" | grep -q "selftest ok" \
  && echo "abi-check: PASS, apps built before the core and SDK changed still load and work." \
  || { echo "abi-check: FAIL"; exit 1; }
