#!/bin/bash
# Baut Blitzbild mit Sandbox für den Mac App Store. Braucht Xcode und xcodegen.
#   scripts/appstore.sh           Archiv bauen und prüfen, ohne Apple-Konto
#   scripts/appstore.sh upload    danach signieren und zu App Store Connect hochladen
# Für den Upload: TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID und ASC_KEY_PATH (Pfad zur .p8-Datei).
# BUILD_NUMBER muss bei jedem Upload steigen; ohne Angabe zählt die Zahl der Commits.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build/appstore
ARCHIVE="$OUT/Blitzbild.xcarchive"
if [ "${1:-}" = upload ]; then : "${TEAM_ID:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${ASC_KEY_PATH:?}"; fi

rm -rf "$OUT"
ICONS="$OUT/Assets.xcassets/AppIcon.appiconset"
mkdir -p "$ICONS"
iconutil -c iconset Resources/AppIcon.icns -o "$OUT/icon.iconset"
cp "$OUT"/icon.iconset/*.png "$ICONS/"
echo '{"info":{"author":"xcode","version":1}}' > "$OUT/Assets.xcassets/Contents.json"
{
    printf '{"info":{"author":"xcode","version":1},"images":['
    separator=
    for size in 16 32 128 256 512; do
        for scale in 1 2; do
            suffix=; [ $scale = 2 ] && suffix=@2x
            printf '%s{"idiom":"mac","size":"%sx%s","scale":"%sx","filename":"icon_%sx%s%s.png"}' "$separator" $size $size $scale $size $size "$suffix"
            separator=,
        done
    done
    printf ']}'
} > "$ICONS/Contents.json"

cp Resources/Info.plist "$OUT/Info.plist"
plutil -replace CFBundleVersion -string "${BUILD_NUMBER:-$(git rev-list --count HEAD)}" "$OUT/Info.plist"
xcodegen generate --quiet

# Ad hoc signieren genügt hier, damit die Sandbox-Rechte im Archiv stehen. Der Export signiert neu.
xcodebuild archive -quiet -project Blitzbild.xcodeproj -scheme Blitzbild -configuration Release \
    -destination "generic/platform=macOS" -archivePath "$ARCHIVE" -derivedDataPath "$OUT/DerivedData" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=-

APP="$ARCHIVE/Products/Applications/Blitzbild.app"
codesign --verify --strict "$APP"
codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q com.apple.security.app-sandbox || { echo "Sandbox fehlt" >&2; exit 1; }
echo "Archiv: $ARCHIVE"
[ "${1:-}" = upload ] || exit 0

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$TEAM_ID</string>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/export" -exportOptionsPlist "$OUT/ExportOptions.plist" \
    -allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
echo "Hochgeladen"
