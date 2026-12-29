#!/bin/bash
# Baut build/Blitzbild.app für Apple Silicon.
#   ./build.sh            Release
#   ./build.sh debug      Debug
#   ./build.sh install    Release bauen und nach /Applications kopieren und starten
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
cp Resources/AppIcon.icns Resources/PrivacyInfo.xcprivacy "$APP/Contents/Resources/"
# Ein festes Zertifikat hält die Freigabe der Bildschirmaufnahme über neue Builds hinweg.
LOCAL="Blitzbild Lokale Signatur"
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY=-
    if security find-identity -p codesigning | grep -q "\"$LOCAL\""; then SIGN_IDENTITY="$LOCAL"; fi
fi
codesign --force --options runtime --entitlements Resources/Blitzbild.entitlements --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict "$APP"
if [ "$MODE" = install ]; then
    pkill -f "^/Applications/Blitzbild.app/Contents/MacOS/Blitzbild" && sleep 1 || true
    rm -rf /Applications/Blitzbild.app
    ditto "$APP" /Applications/Blitzbild.app
    APP=/Applications/Blitzbild.app
    open "$APP"
fi
echo "Fertig: $APP"
