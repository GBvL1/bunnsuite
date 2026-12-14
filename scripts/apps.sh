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
for spec in scripts/store/*.json; do
  ID=$(python3 -c "import json,sys;print(json.load(open('$spec'))['id'])")
  DIR=$(python3 -c "import json,sys;print(json.load(open('$spec'))['dir'])")
  # Each app has its own version (scripts/store/<id>.json "version"); bump it to ship an update of just that app.
  VER=$(python3 -c "import json;print(json.load(open('$spec')).get('version', '$VERSION'))")
  MOD="Bunn$DIR"
  for ARCH in arm64 x86_64; do
    swiftc -O -swift-version 5 -parse-as-library -sdk "$SDK" -target "$ARCH-apple-macosx14.0" \
      -module-name "$MOD" -emit-library -I ".build/mod-$ARCH" -L ".build/lib-$ARCH" -lBunnSDK \
      -Xlinker -rpath -Xlinker @executable_path/../Frameworks -Xlinker -rpath -Xlinker @executable_path \
      -Xlinker -install_name -Xlinker "@rpath/$ID.dylib" \
      $(find "Sources/$DIR" -name '*.swift') -o ".build/plug-$ID-$ARCH.dylib"
  done
  STAGE=".build/stage-$ID"; rm -rf "$STAGE"; mkdir -p "$STAGE"
  lipo -create ".build/plug-$ID-arm64.dylib" ".build/plug-$ID-x86_64.dylib" -output "$STAGE/module.dylib"
  codesign --force --sign - "$STAGE/module.dylib"
  printf '{"id":"%s","version":"%s","coreBuild":"%s","sdk":"%s"}' "$ID" "$VER" "$CORE" "$SDKV" > "$STAGE/manifest.json"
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
    apps.append({"id": s["id"], "title": s["title"], "subtitle": s["subtitle"], "about": s["about"], "symbol": s["symbol"], "tint": s["tint"],
                 "version": version, "coreBuild": core, "sdk": sdk, "file": zipname, "size": os.path.getsize(".build/apps/" + zipname), "sig": sig})
json.dump({"schema": 1, "apps": apps}, open(".build/apps/apps.json", "w"), indent=1)
PY
echo "Apps: $OUT/apps.json"
