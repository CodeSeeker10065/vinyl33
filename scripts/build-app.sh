#!/bin/bash
# Builds the SwiftPM executable and assembles a signed .app bundle.
#   --install  copy to /Applications and open it
#   --run      open the built app
#   --dmg      universal (Apple Silicon + Intel) build, packed as build/Vinyl33-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "${1:-}" == "--dmg" ]]; then
    swift build -c release --arch arm64 --arch x86_64
    BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Vinyl33"
else
    swift build -c release
    BIN=.build/release/Vinyl33
fi

APP="build/Vinyl 33⅓.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Vinyl33"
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
elif [[ "${1:-}" == "--dmg" ]]; then
    VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
    DMG="build/Vinyl33-$VERSION.dmg"
    STAGE="$(mktemp -d)/Vinyl 33⅓"
    mkdir -p "$STAGE"
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"   # drag-to-install target
    rm -f "$DMG"
    hdiutil create -volname "Vinyl 33⅓" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
    rm -rf "$(dirname "$STAGE")"
    echo "Built $DMG"
fi
