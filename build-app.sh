#!/bin/bash
# Builds Nivra.app (release) and installs it into /Applications.
# Usage: ./build-app.sh                  build and install
#        ./build-app.sh --no-install     build only (leaves ./Nivra.app)
#        ./build-app.sh --zip            build and make Nivra-<version>.zip for a GitHub release
#        VERSION=0.2.0 ./build-app.sh --zip
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${VERSION:-0.1.5}"

APP="Nivra.app"
echo "Building release binary..."
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Nivra"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Nivra"
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Nivra</string>
    <key>CFBundleDisplayName</key><string>Nivra</string>
    <key>CFBundleIdentifier</key><string>app.nivra.mac</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleExecutable</key><string>Nivra</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSLocalNetworkUsageDescription</key><string>Nivra finds your other Macs on this network so you can send them wallpapers.</string>
    <key>NSBonjourServices</key><array><string>_nivra._tcp</string><string>_nivraphone._tcp</string></array>
</dict>
</plist>
PLIST

# Ad-hoc signature: enough to run on your own Mac and for Login Items.
# Hardened runtime: blocks code injection into the app.
codesign --force --deep --options runtime --sign - "$APP"

if [[ "${1:-}" == "--zip" ]]; then
    ZIP="Nivra-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "Built ./$ZIP (version $VERSION). Attach it to a GitHub release tagged v$VERSION."
    exit 0
fi

if [[ "${1:-}" == "--no-install" ]]; then
    echo "Built ./$APP"
    exit 0
fi

pkill -x Nivra 2>/dev/null || true
pkill -x Driftwall 2>/dev/null || true   # the app before it was renamed
sleep 1
rm -rf "/Applications/$APP" "/Applications/Driftwall.app"   # also clears the copy from before the rename
cp -R "$APP" "/Applications/$APP"
echo "Installed /Applications/$APP"
open "/Applications/$APP"
