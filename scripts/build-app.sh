#!/bin/bash
# Builds the SwiftPM executable and assembles a signed .app bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/Vinyl 33⅓.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Vinyl33 "$APP/Contents/MacOS/Vinyl33"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

codesign --force --sign - --identifier com.tohjingwei.vinyl33 "$APP"

echo "Built $APP"
if [[ "${1:-}" == "--install" ]]; then
    rm -rf "/Applications/Vinyl 33⅓.app"
    cp -R "$APP" "/Applications/Vinyl 33⅓.app"
    echo "Installed to /Applications"
    open "/Applications/Vinyl 33⅓.app"
elif [[ "${1:-}" == "--run" ]]; then
    open "$APP"
fi
