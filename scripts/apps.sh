#!/bin/sh
# Builds the downloadable apps (Sources/Commute, Sources/PictureSwap) against the core that bundle.sh just built,
# and writes a signed local catalog to .build/apps/ (apps.json + one zip per app). Publishing it is a separate, manual step.
set -e
cd "$(dirname "$0")/.."
VERSION=${VERSION:?run through scripts/bundle.sh}
SDK=${SDK:?run through scripts/bundle.sh}
SDKV=$(cat .build/sdk-version.txt)
MAJOR=${SDKV%%.*}
CORE="sdk$MAJOR"   # the catalog's coreBuild field: 0.7 apps require it, and no 0.7 core hash equals this, so they skip these entries
OUT=.build/apps
rm -rf "$OUT"; mkdir -p "$OUT"
LIST=
# A plugin is rebuilt only when its sources, its store json, the SDK or the SDK path changed (stamps from bundle.sh); BUNN_CLEAN=1 rebuilds all.
fresh() {
  [ -z "$BUNN_CLEAN" ] || return 1
  [ "$(cat ".build/stamps/$1" 2>/dev/null)" = "$2" ] || return 1
  shift 2
  for o in "$@"; do [ -e "$o" ] || return 1; done
}
build_plugin() {   # build_plugin <spec>: compile both chips, stage the signed dylib and manifest
  spec=$1
  ID=$(python3 -c "import json;print(json.load(open('$spec'))['id'])")
  DIR=$(python3 -c "import json;print(json.load(open('$spec'))['dir'])")
  VER=$(python3 -c "import json;print(json.load(open('$spec')).get('version', '$VERSION'))")
  MOD="Bunn$DIR"
  H=$(shasum $(find "Sources/$DIR" -name '*.swift' | sort) "$spec" | shasum | cut -c1-40)$(cat .build/stamps/sdk-src)
  STAGE=".build/stage-$ID"
  if fresh "plug-$ID" "$H" "$STAGE/module.dylib" "$STAGE/manifest.json"; then return 0; fi
  PA=
  for ARCH in arm64 x86_64; do
    swiftc -O -swift-version 5 -parse-as-library -sdk "$SDK" -target "$ARCH-apple-macosx14.0" \
      -module-name "$MOD" -emit-library -I ".build/mod-$ARCH" -L ".build/lib-$ARCH" -lBunnSDK \
      -Xlinker -rpath -Xlinker @executable_path/../Frameworks -Xlinker -rpath -Xlinker @executable_path \
      -Xlinker -install_name -Xlinker "@rpath/$ID.dylib" \
      $(find "Sources/$DIR" -name '*.swift') -o ".build/plug-$ID-$ARCH.dylib" &
    PA="$PA $!"
  done
  for q in $PA; do wait "$q" || return 1; done
  rm -rf "$STAGE"; mkdir -p "$STAGE"
  lipo -create ".build/plug-$ID-arm64.dylib" ".build/plug-$ID-x86_64.dylib" -output "$STAGE/module.dylib"
  codesign --force --sign - "$STAGE/module.dylib"
  printf '{"id":"%s","version":"%s","coreBuild":"%s","sdk":"%s"}' "$ID" "$VER" "$CORE" "$SDKV" > "$STAGE/manifest.json"
  printf '%s' "$H" > ".build/stamps/plug-$ID"
}
PIDS=
for spec in scripts/store/*.json; do
  ID=$(python3 -c "import json;print(json.load(open('$spec'))['id'])")
  build_plugin "$spec" > ".build/plug-$ID.log" 2>&1 &
  PIDS="$PIDS $!:$ID"
done
for pi in $PIDS; do
  wait "${pi%%:*}" || { cat ".build/plug-${pi#*:}.log"; echo "apps.sh: ${pi#*:} failed"; exit 1; }
done
for spec in scripts/store/*.json; do
  ID=$(python3 -c "import json;print(json.load(open('$spec'))['id'])")
  VER=$(python3 -c "import json;print(json.load(open('$spec')).get('version', '$VERSION'))")
  STAGE=".build/stage-$ID"
  ZIP="$ID-$VER-sdk$SDKV.zip"
  ditto -c -k "$STAGE" "$OUT/$ZIP"
  SIG=$(.build/sign sign scripts/apps.key "$ID|$VER|$SDKV|" "$OUT/$ZIP")
  LIST="$LIST $spec|$ZIP|$SIG|$VER"
done
python3 - "$CORE" "$SDKV" $LIST <<'PY'
import json, os, sys
core, sdk, *items = sys.argv[1:]
apps = []
for it in items:
    spec, zipname, sig, version = it.split("|")
    s = json.load(open(spec))
    apps.append({"id": s["id"], "title": s["title"], "subtitle": s["subtitle"], "about": s["about"], "symbol": s["symbol"], "tint": s["tint"], "mascot": s.get("mascot"),
                 "version": version, "coreBuild": core, "sdk": sdk, "file": zipname, "size": os.path.getsize(".build/apps/" + zipname), "sig": sig})
json.dump({"schema": 1, "apps": apps}, open(".build/apps/apps.json", "w"), indent=1)
PY
echo "Apps: $OUT/apps.json"
