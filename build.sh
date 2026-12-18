#!/bin/zsh
# Usage: ./build.sh           build build/DBoss.app
#        ./build.sh install   also copy it to ~/Applications
#        ./build.sh dmg       also create build/DBoss.dmg
set -euo pipefail
cd "${0:A:h}"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/DBoss"

APP="build/DBoss.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DBoss"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# A stable signing identity keeps the audio-capture permission across rebuilds.
IDENTITY="$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')"
if [[ -z "$IDENTITY" ]]; then
    echo "No Apple Development identity found, signing ad hoc (permission will be re-asked after each build)"
    IDENTITY="-"
fi
codesign --force --sign "$IDENTITY" --timestamp=none "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
    mkdir -p "$HOME/Applications"
    pkill -x DBoss 2>/dev/null || true
    rm -rf "$HOME/Applications/DBoss.app"
    cp -R "$APP" "$HOME/Applications/DBoss.app"
    echo "Installed to ~/Applications/DBoss.app"
fi

if [[ "${1:-}" == "dmg" ]]; then
    DMG="build/DBoss.dmg"
    STAGING=$(mktemp -d)
    cp -R "$APP" "$STAGING/"
    ln -s /Applications "$STAGING/Applications"
    cp Resources/AppIcon.icns "$STAGING/.VolumeIcon.icns"
    rm -f "$DMG"
    # The custom-icon flag only sticks when set on the mounted volume, so build a writable image first.
    RW="$(mktemp -d)/DBoss-rw.dmg"
    MNT="$(mktemp -d)"
    hdiutil create -volname "DBoss" -srcfolder "$STAGING" -ov -format UDRW "$RW" > /dev/null
    hdiutil attach "$RW" -mountpoint "$MNT" -nobrowse -quiet
    SetFile -a C "$MNT"
    hdiutil detach "$MNT" -quiet
    hdiutil convert "$RW" -format UDZO -o "$DMG" -ov > /dev/null
    rm -rf "$STAGING" "${RW:h}" "$MNT"
    echo "Created $DMG"
fi
