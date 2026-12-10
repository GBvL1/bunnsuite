#!/bin/zsh
# Builds PictureSwap.app (app + widget) without Xcode.
# One build works for both of you; pairing happens in the app with a code.
set -euo pipefail
cd "${0:A:h}"

SERVER_URL=https://jlaldpxjshmgtozhxcnx.supabase.co/functions/v1/pictureswap
BUILD=build
APP=$BUILD/PictureSwap.app
WIDGET=$APP/Contents/PlugIns/PictureSwapWidget.appex
BUNDLE_ID=local.pictureswap
MIN_OS=14.0
# A free Apple ID signing identity is needed: the app group (shared settings) is tied to its team ID.
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/{print $2; exit}')
[[ -n $IDENTITY ]] || { echo "No 'Apple Development' identity. Sign in with your Apple ID in Xcode or Keychain first."; exit 1; }
TEAM=$(security find-certificate -c "$IDENTITY" -p | openssl x509 -noout -subject | sed -E 's/.*OU=([A-Z0-9]+).*/\1/')
APP_GROUP=$TEAM.pictureswap

rm -rf "$BUILD" && mkdir -p "$APP/Contents/MacOS" "$WIDGET/Contents/MacOS"

cat > "$BUILD/Config.swift" <<EOF
enum Config {
    static let serverURL = "$SERVER_URL"
    static let appGroup = "$APP_GROUP"
}
EOF

SWIFT=(swiftc -O -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos$MIN_OS")
"${SWIFT[@]}" App/App.swift Shared/Shared.swift "$BUILD/Config.swift" -o "$APP/Contents/MacOS/PictureSwap"
"${SWIFT[@]}" -application-extension Widget/Widget.swift Shared/Shared.swift "$BUILD/Config.swift" -o "$WIDGET/Contents/MacOS/PictureSwapWidget"

plist() { # path, bundle id, executable, package type, extra xml
cat > "$1" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$2</string>
  <key>CFBundleExecutable</key><string>$3</string>
  <key>CFBundleName</key><string>PictureSwap</string>
  <key>CFBundleDisplayName</key><string>PictureSwap</string>
  <key>CFBundlePackageType</key><string>$4</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  $5
</dict></plist>
EOF
}
plist "$APP/Contents/Info.plist" "$BUNDLE_ID" PictureSwap APPL "<key>NSPrincipalClass</key><string>NSApplication</string>"
plist "$WIDGET/Contents/Info.plist" "$BUNDLE_ID.widget" PictureSwapWidget XPC! \
  "<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>"

ent() { # path, extra entitlement xml
cat > "$1" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.app-sandbox</key><true/>
  <key>com.apple.security.network.client</key><true/>
  <key>com.apple.security.application-groups</key><array><string>$APP_GROUP</string></array>
  $2
</dict></plist>
EOF
}
ent "$BUILD/widget.entitlements" ""
ent "$BUILD/app.entitlements" "<key>com.apple.security.files.user-selected.read-only</key><true/>"

codesign --force --sign "$IDENTITY" --entitlements "$BUILD/widget.entitlements" "$WIDGET"
codesign --force --sign "$IDENTITY" --entitlements "$BUILD/app.entitlements" "$APP"
codesign --verify --deep --strict "$APP"

(cd "$BUILD" && ditto -c -k --keepParent PictureSwap.app PictureSwap.zip)
echo "Built $APP (signed with: $IDENTITY)"
echo "Zip to send: $BUILD/PictureSwap.zip"
