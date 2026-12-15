#!/bin/sh
# Builds Bunnsuite.app in the project folder.
set -e
VERSION=1.2.1
cd "$(dirname "$0")/.."
# Plain swiftc (no SwiftPM/Xcode needed). The 27 SDK needs Xcode's SwiftUI macro plugin, so prefer 26.x if present.
SDK=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk 2>/dev/null | sort -V | tail -1)
[ -n "$SDK" ] || SDK=$(xcrun --show-sdk-path)
mkdir -p .build
# Store signing key: made once. The public half is compiled into the app; the private half (scripts/apps.key, never in git) signs the downloadable apps.
[ .build/sign -nt scripts/sign.swift ] || swiftc -O -sdk "$SDK" scripts/sign.swift -o .build/sign
[ -f scripts/apps.key ] || .build/sign keygen scripts/apps.key scripts/apps.pub
sh scripts/sparkle.sh
# Three layers. BunnSDK (Sources/SDK + the shared feed files) is the stable library downloaded apps link to; it is built with
# library evolution, so apps built against SDK 1.x keep loading after any core or SDK 1.y update (docs/sdk.md).
# BunnKit is the core (everything else except the downloadable apps); the executable just starts it.
SDK_SRC="$(find Sources/SDK -name '*.swift' | sort) Sources/Shared/TravelFeed.swift Sources/Shared/WidgetFeed.swift Sources/Shared/PictureSwapCore.swift Sources/Shared/ShareUpload.swift"
CORE_SRC=$(find Sources -name '*.swift' -not -path 'Sources/Commute/*' -not -path 'Sources/Fall/*' -not -path 'Sources/Awake/*' -not -path 'Sources/Count/*' -not -path 'Sources/Sky/*' -not -path 'Sources/Pet/*' -not -path 'Sources/Basket/*' -not -path 'Sources/PictureSwap/*' -not -path 'Sources/Clock/*' -not -path 'Sources/Planner/*' -not -path 'Sources/Weather/*' -not -path 'Sources/SDK/*' \
  -not -name TravelFeed.swift -not -name WidgetFeed.swift -not -name PictureSwapCore.swift -not -name ShareUpload.swift | sort)
printf 'enum StoreKey { static let publicKey = "%s" }\n' "$(cat scripts/apps.pub)" > .build/StoreKey.swift
SDKV=$(sed -n 's/.*sdkVersion = "\(.*\)".*/\1/p' Sources/SDK/Bunn.swift)
printf '%s' "$SDKV" > .build/sdk-version.txt
# Incremental: each step is skipped when a hash of its inputs matches the stamp from its last successful run (.build/stamps).
# BUNN_CLEAN=1 ignores the stamps (releases always do). Both chips build at the same time.
T_START=$(date +%s)
[ -z "$BUNN_CLEAN" ] || rm -rf .build/stamps
mkdir -p .build/stamps
fresh() {   # fresh <step> <hash> <output files...>: true when the stamp matches and every output still exists
  [ -z "$BUNN_CLEAN" ] || return 1
  [ "$(cat ".build/stamps/$1" 2>/dev/null)" = "$2" ] || return 1
  shift 2
  for o in "$@"; do [ -e "$o" ] || return 1; done
}
mark() { printf '%s' "$2" > ".build/stamps/$1"; }
hashof() { shasum "$@" | shasum | cut -c1-40; }
SDKH=$(hashof $SDK_SRC)$(printf '%s' "$SDK" | shasum | cut -c1-8)
COREH=$(hashof $CORE_SRC .build/StoreKey.swift scripts/main.swift)
WIDGETH=$(hashof Widget/*.swift Sources/Shared/*.swift Sources/Clock/ClockFeed.swift Sources/Fall/FallFeed.swift Sources/Count/CountFeed.swift Sources/Sky/SkyFeed.swift Sources/Basket/BasketFeed.swift)
printf '%s' "$SDKH" > .build/stamps/sdk-src   # apps.sh rebuilds a plugin when this changes
build_arch() {
  ARCH=$1
  mkdir -p ".build/mod-$ARCH" ".build/lib-$ARCH"
  if ! fresh "sdk-$ARCH" "$SDKH" ".build/lib-$ARCH/libBunnSDK.dylib" ".build/mod-$ARCH/BunnSDK.swiftmodule"; then
    swiftc -O -swift-version 5 -parse-as-library -sdk "$SDK" -target "$ARCH-apple-macosx14.0" \
      -module-name BunnSDK -emit-library -emit-module -emit-module-path ".build/mod-$ARCH/BunnSDK.swiftmodule" \
      -enable-library-evolution -emit-module-interface-path ".build/mod-$ARCH/BunnSDK.swiftinterface" \
      -Xlinker -install_name -Xlinker @rpath/libBunnSDK.dylib \
      $SDK_SRC -o ".build/lib-$ARCH/libBunnSDK.dylib"
    mark "sdk-$ARCH" "$SDKH"
  fi
  KH="$SDKH$COREH"   # the core and the executable also depend on the SDK it links
  if ! fresh "core-$ARCH" "$KH" ".build/lib-$ARCH/libBunnKit.dylib" ".build/Bunnsuite-$ARCH"; then
    swiftc -O -swift-version 5 -parse-as-library -sdk "$SDK" -target "$ARCH-apple-macosx14.0" \
      -module-name BunnKit -emit-library -I ".build/mod-$ARCH" -L ".build/lib-$ARCH" -lBunnSDK -F .build/sparkle -framework Sparkle \
      -Xlinker -rpath -Xlinker @loader_path \
      -Xlinker -install_name -Xlinker @rpath/libBunnKit.dylib \
      -emit-module -emit-module-path ".build/mod-$ARCH/BunnKit.swiftmodule" \
      $CORE_SRC .build/StoreKey.swift -o ".build/lib-$ARCH/libBunnKit.dylib"
    swiftc -O -swift-version 5 -sdk "$SDK" -target "$ARCH-apple-macosx14.0" -I ".build/mod-$ARCH" -L ".build/lib-$ARCH" -lBunnKit -lBunnSDK -F .build/sparkle \
      -Xlinker -rpath -Xlinker @executable_path/../Frameworks -Xlinker -rpath -Xlinker @executable_path \
      scripts/main.swift -o ".build/Bunnsuite-$ARCH"
    mark "core-$ARCH" "$KH"
  fi
  # Desktop widget: a WidgetKit extension that reads what the app writes (Sources/Shared/WidgetFeed.swift).
  if ! fresh "widget-$ARCH" "$WIDGETH" ".build/BunnsuiteWidget-$ARCH"; then
    swiftc -O -swift-version 5 -parse-as-library -sdk "$SDK" -target "$ARCH-apple-macosx14.0" -application-extension \
      -Xlinker -e -Xlinker _NSExtensionMain Widget/*.swift Sources/Shared/*.swift Sources/Clock/ClockFeed.swift Sources/Fall/FallFeed.swift Sources/Count/CountFeed.swift Sources/Sky/SkyFeed.swift Sources/Basket/BasketFeed.swift -o ".build/BunnsuiteWidget-$ARCH"
    mark "widget-$ARCH" "$WIDGETH"
  fi
}
build_arch arm64 > .build/build-arm64.log 2>&1 & P1=$!
build_arch x86_64 > .build/build-x86_64.log 2>&1 & P2=$!
OK=1; wait $P1 || OK=0; wait $P2 || OK=0
if [ $OK = 0 ]; then cat .build/build-arm64.log .build/build-x86_64.log; echo "bundle.sh: build failed"; exit 1; fi
grep -h "error:" .build/build-arm64.log .build/build-x86_64.log || true
echo "[time] core, SDK and widget: $(( $(date +%s) - T_START ))s"
lipo -create .build/Bunnsuite-arm64 .build/Bunnsuite-x86_64 -output .build/Bunnsuite
for L in BunnKit BunnSDK; do lipo -create .build/lib-arm64/lib$L.dylib .build/lib-x86_64/lib$L.dylib -output .build/lib$L.dylib; done   # next to .build/Bunnsuite for dev runs
lipo -create .build/BunnsuiteWidget-arm64 .build/BunnsuiteWidget-x86_64 -output .build/BunnsuiteWidget
sh scripts/abi-guard.sh   # BunnSDK may only grow within a major version
# Downloadable apps and their signed local catalog (.build/apps).
T_APPS=$(date +%s)
SDK="$SDK" VERSION="$VERSION" sh scripts/apps.sh
echo "[time] apps: $(( $(date +%s) - T_APPS ))s"
APP=Bunnsuite.app/Contents
rm -rf Bunnsuite.app
mkdir -p "$APP/MacOS"
cp .build/Bunnsuite "$APP/MacOS/"
mkdir -p "$APP/Frameworks"
cp .build/libBunnKit.dylib .build/libBunnSDK.dylib "$APP/Frameworks/"
ditto .build/sparkle/Sparkle.framework "$APP/Frameworks/Sparkle.framework"
mkdir -p "$APP/Resources" .build/AppIcon.iconset
.build/Bunnsuite --icon .build/icon.png
for s in 16 32 128 256 512; do
  sips -z $s $s .build/icon.png --out .build/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) .build/icon.png --out .build/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns .build/AppIcon.iconset -o "$APP/Resources/AppIcon.icns"
# Standard apps ship inside the app (and next to the dev build); a newer download from the store wins over them.
rm -rf .build/standard; mkdir -p .build/standard "$APP/Resources/Apps"
for spec in scripts/store/*.json; do
  if python3 -c "import json,sys;sys.exit(0 if json.load(open('$spec')).get('standard') else 1)"; then
    ID=$(python3 -c "import json;print(json.load(open('$spec'))['id'])")
    cp -R ".build/stage-$ID" ".build/standard/$ID"; cp -R ".build/stage-$ID" "$APP/Resources/Apps/$ID"
  fi
done
# Bunnclock's notification sounds: the app's own copies, so a notification can use the one picked in the Timer tab.
for n in Glass Ping Hero Submarine Funk Purr Tink; do cp "/System/Library/Sounds/$n.aiff" "$APP/Resources/"; done
# Optional Google Calendar client (scripts/google.env, not in git; see scripts/google.env.example). Without it the Google option is hidden.
if [ -f scripts/google.env ]; then . scripts/google.env; fi
cat > "$APP/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>app.bunnsuite</string><key>CFBundleURLSchemes</key><array><string>bunnsuite</string></array></dict></array>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleName</key><string>Bunnsuite</string>
  <key>CFBundleIdentifier</key><string>app.bunnsuite</string>
  <key>CFBundleExecutable</key><string>Bunnsuite</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>GoogleClientID</key><string>${GOOGLE_CLIENT_ID:-}</string>
  <key>GoogleClientSecret</key><string>${GOOGLE_CLIENT_SECRET:-}</string>
  <key>SUFeedURL</key><string>https://gbvl1.github.io/bunnsuite/appcast.xml</string>
  <key>SUPublicEDKey</key><string>$(cat scripts/apps.pub)</string>
  <key>SUEnableAutomaticChecks</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Shows your day and next event, and the forecast where it happens.</string>
  <key>NSRemindersFullAccessUsageDescription</key><string>Shows the reminders due today next to your day.</string>
  <key>NSCalendarsUsageDescription</key><string>Shows your day and next event, and the forecast where it happens.</string>
  <key>NSContactsUsageDescription</key><string>Counts down to your contacts' birthdays.</string>
  <key>NSLocationUsageDescription</key><string>Shows the weather where you are.</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>Shows the weather where you are.</string>
</dict></plist>
PLIST
WX="$APP/PlugIns/BunnsuiteWidget.appex/Contents"
mkdir -p "$WX/MacOS"
cp .build/BunnsuiteWidget "$WX/MacOS/"
sed "s/VERSION/$VERSION/g" Widget/Info.plist > "$WX/Info.plist"
# The extension is signed first, with its sandbox entitlements; then the app around it.
codesign --force --sign - --entitlements Widget/Widget.entitlements "$APP/PlugIns/BunnsuiteWidget.appex"
codesign --force --deep --sign - "$APP/Frameworks/Sparkle.framework"
codesign --force --sign - "$APP/Frameworks/libBunnSDK.dylib"
codesign --force --sign - "$APP/Frameworks/libBunnKit.dylib"
codesign --force --sign - Bunnsuite.app
echo "Built $(pwd)/Bunnsuite.app in $(( $(date +%s) - T_START ))s"
