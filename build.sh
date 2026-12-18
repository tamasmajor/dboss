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
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/DBoss"
cp Resources/Info.plist "$APP/Contents/Info.plist"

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
    rm -f "$DMG"
    hdiutil create -volname "DBoss" -srcfolder "$STAGING" -ov -format UDZO "$DMG"
    rm -rf "$STAGING"
    echo "Created $DMG"
fi
