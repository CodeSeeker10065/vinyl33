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
cp -R Resources/WhatsNew "$APP/Contents/Resources/WhatsNew" # the What's New crate's notes and pictures
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts" # what a friend's record is written with, and their licences
cp -R Resources/Gift "$APP/Contents/Resources/Gift" # the card and the paper it's written on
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
    WORK="$(mktemp -d)"
    STAGE="$WORK/Vinyl 33⅓"
    SHORTCUT="3 - If blocked, Open Security Settings"
    mkdir -p "$STAGE/.background"
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"   # drag-to-install target
    # The window's background: the three steps over the three icons.
    swift scripts/dmg-background.swift "$WORK/background"
    tiffutil -cathidpicheck "$WORK/background.png" "$WORK/background@2x.png" \
        -out "$STAGE/.background/background.tiff" >/dev/null 2>&1
    # Not notarized, so macOS blocks the first launch with a dialog whose
    # buttons we can't change. This shortcut opens Privacy & Security, where
    # the "Open Anyway" button lives.
    cat > "$STAGE/$SHORTCUT.webloc" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>URL</key>
	<string>x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension</string>
</dict>
</plist>
PLIST
    # Built writable first so Finder can lay the window out, then compressed.
    rm -f "$DMG"
    hdiutil create -volname "Vinyl 33⅓" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$WORK/rw.dmg" >/dev/null
    MOUNT=$(hdiutil attach "$WORK/rw.dmg" -readwrite -noverify -noautoopen | awk -F'\t' '/\/Volumes\//{print $NF}')
    # Icons sit under the steps drawn in the background (dmg-background.swift's columns).
    if ! osascript - "$MOUNT" "$SHORTCUT.webloc" <<'APPLESCRIPT' >/dev/null; then
on run {mountPath, shortcut}
    tell application "Finder"
        set disk_ to item (POSIX file mountPath as alias)
        open disk_
        set win to container window of disk_
        set current view of win to icon view
        set toolbar visible of win to false
        set statusbar visible of win to false
        set sidebar width of win to 0
        set bounds of win to {200, 120, 840, 548}
        set opts to icon view options of win
        set arrangement of opts to not arranged
        set icon size of opts to 96
        set text size of opts to 12
        set background picture of opts to file ".background:background.tiff" of disk_
        set position of item "Vinyl 33⅓.app" of disk_ to {120, 230}
        set position of item "Applications" of disk_ to {320, 230}
        set position of item shortcut of disk_ to {520, 230}
        -- Out of sight for anyone who has Finder show hidden files.
        try
            set position of item ".background" of disk_ to {120, 700}
        end try
        update disk_ without registering applications
        delay 1
        close win
    end tell
end run
APPLESCRIPT
        echo "warning: couldn't lay out the disk image window (Finder scripting not allowed?); it opens with the plain layout" >&2
    fi
    # The shortcut's name reads as a step, without ".webloc".
    if command -v SetFile >/dev/null; then SetFile -a E "$MOUNT/$SHORTCUT.webloc"; fi
    rm -rf "$MOUNT/.fseventsd"
    sync
    hdiutil detach "$MOUNT" >/dev/null
    hdiutil convert "$WORK/rw.dmg" -format UDZO -o "$DMG" >/dev/null
    rm -rf "$WORK"
    echo "Built $DMG"
fi
