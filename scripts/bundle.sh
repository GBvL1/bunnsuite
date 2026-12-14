#!/bin/sh
# Builds Bunnsuite.app in the project folder.
set -e
VERSION=0.6
cd "$(dirname "$0")/.."
# Plain swiftc (no SwiftPM/Xcode needed). The 27 SDK needs Xcode's SwiftUI macro plugin, so prefer 26.x if present.
SDK=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk 2>/dev/null | sort -V | tail -1)
[ -n "$SDK" ] || SDK=$(xcrun --show-sdk-path)
mkdir -p .build
# Store signing key: made once. The public half is compiled into the app; the private half (scripts/apps.key, never in git) signs the downloadable apps.
swiftc -O -sdk "$SDK" scripts/sign.swift -o .build/sign
[ -f scripts/apps.key ] || .build/sign keygen scripts/apps.key scripts/apps.pub
# The core: everything except the downloadable apps, built as the BunnKit library (a thin executable calls into it).
CORE_SRC=$(find Sources -name '*.swift' -not -path 'Sources/Commute/*' -not -path 'Sources/PictureSwap/*' | sort)
printf 'enum StoreKey { static let publicKey = "%s" }\n' "$(cat scripts/apps.pub)" > .build/StoreKey.swift
# The core build id: any change to the core makes downloaded apps built before it unloadable, and the store fetches matching ones.
CORE=$(cat $CORE_SRC .build/StoreKey.swift | shasum -a 256 | cut -c1-16)
printf 'enum CoreBuild { static let id = "%s" }\n' "$CORE" > .build/CoreBuild.swift
printf '%s' "$CORE" > .build/core-build.txt
for ARCH in arm64 x86_64; do
  mkdir -p ".build/mod-$ARCH" ".build/lib-$ARCH"
  # -enable-testing lets downloaded apps `@testable import BunnKit` instead of everything being public.
  swiftc -O -swift-version 5 -parse-as-library -sdk "$SDK" -target "$ARCH-apple-macosx14.0" \
    -module-name BunnKit -emit-library -emit-module -emit-module-path ".build/mod-$ARCH/BunnKit.swiftmodule" -enable-testing \
    -Xlinker -install_name -Xlinker @rpath/libBunnKit.dylib \
    $CORE_SRC .build/CoreBuild.swift .build/StoreKey.swift -o ".build/lib-$ARCH/libBunnKit.dylib"
  swiftc -O -swift-version 5 -sdk "$SDK" -target "$ARCH-apple-macosx14.0" -I ".build/mod-$ARCH" -L ".build/lib-$ARCH" -lBunnKit \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks -Xlinker -rpath -Xlinker @executable_path \
    scripts/main.swift -o .build/Bunnsuite-$ARCH
  # Desktop widget: a WidgetKit extension that reads what the app writes (Sources/Shared/WidgetFeed.swift).
  swiftc -O -swift-version 5 -parse-as-library -sdk "$SDK" -target "$ARCH-apple-macosx14.0" -application-extension \
    -Xlinker -e -Xlinker _NSExtensionMain Widget/*.swift Sources/Shared/*.swift -o .build/BunnsuiteWidget-$ARCH
done
lipo -create .build/Bunnsuite-arm64 .build/Bunnsuite-x86_64 -output .build/Bunnsuite
lipo -create .build/lib-arm64/libBunnKit.dylib .build/lib-x86_64/libBunnKit.dylib -output .build/libBunnKit.dylib   # next to .build/Bunnsuite for dev runs
lipo -create .build/BunnsuiteWidget-arm64 .build/BunnsuiteWidget-x86_64 -output .build/BunnsuiteWidget
# Downloadable apps and their signed local catalog (.build/apps).
SDK="$SDK" VERSION="$VERSION" sh scripts/apps.sh
APP=Bunnsuite.app/Contents
rm -rf Bunnsuite.app
mkdir -p "$APP/MacOS"
cp .build/Bunnsuite "$APP/MacOS/"
mkdir -p "$APP/Frameworks"
cp .build/libBunnKit.dylib "$APP/Frameworks/"
mkdir -p "$APP/Resources" .build/AppIcon.iconset
.build/Bunnsuite --icon .build/icon.png
for s in 16 32 128 256 512; do
  sips -z $s $s .build/icon.png --out .build/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) .build/icon.png --out .build/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns .build/AppIcon.iconset -o "$APP/Resources/AppIcon.icns"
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
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Shows your day and next event, and the forecast where it happens.</string>
  <key>NSRemindersFullAccessUsageDescription</key><string>Shows the reminders due today next to your day.</string>
  <key>NSCalendarsUsageDescription</key><string>Shows your day and next event, and the forecast where it happens.</string>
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
codesign --force --sign - "$APP/Frameworks/libBunnKit.dylib"
codesign --force --sign - Bunnsuite.app
echo "Built $(pwd)/Bunnsuite.app"
