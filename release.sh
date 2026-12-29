#!/bin/bash
# Builds a universal, Developer ID-signed SonicVisualZ.app and zips it into dist/.
# Usage: ./release.sh [version]
#
# Notarization runs when a notarytool keychain profile exists (default name "SonicVisualZ",
# override with NOTARY_PROFILE). Create one once with:
#   xcrun notarytool store-credentials SonicVisualZ --apple-id <id> --team-id <team>
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)}"
PROFILE="${NOTARY_PROFILE:-SonicVisualZ}"
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
if [ -z "$IDENTITY" ]; then
    echo "No Developer ID Application certificate found in the keychain." >&2
    exit 1
fi

swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

APP="dist/SonicVisualZ.app"
ZIP="dist/SonicVisualZ-$VERSION.zip"
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/SonicVisualZ" "$APP/Contents/MacOS/SonicVisualZ"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
cp -R Shaders "$APP/Contents/Resources/Shaders"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"

if xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
    xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
    xcrun stapler staple "$APP"
    rm "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "Notarized and stapled."
else
    echo "NOT notarized: no notarytool profile named '$PROFILE'."
fi

echo "Built $ZIP"
