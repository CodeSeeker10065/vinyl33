#!/bin/bash
# Builds the SwiftPM executable and assembles a signed .app bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP=build/Platter.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Platter "$APP/Contents/MacOS/Platter"
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

codesign --force --sign - --identifier com.tohjingwei.Platter "$APP"

echo "Built $APP"
if [[ "${1:-}" == "--run" ]]; then
    open "$APP"
fi
