#!/bin/bash
# Baut build/Blitzbild.app für Apple Silicon.
#   ./build.sh            Release
#   ./build.sh debug      Debug (mit --demo <bild.png>)
#   ./build.sh install    Release bauen und nach /Applications kopieren
set -euo pipefail
cd "$(dirname "$0")"
MODE="${1:-release}"
CONFIG=release; [ "$MODE" = debug ] && CONFIG=debug
swift build -c "$CONFIG" --arch arm64
BIN="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)/Blitzbild"
APP=build/Blitzbild.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
if [ "$MODE" = install ]; then
    rm -rf /Applications/Blitzbild.app
    ditto "$APP" /Applications/Blitzbild.app
    APP=/Applications/Blitzbild.app
fi
echo "Fertig: $APP"
