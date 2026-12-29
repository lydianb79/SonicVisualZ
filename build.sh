#!/bin/bash
# Builds build/SonicVisualZ.app
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="build/SonicVisualZ.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/SonicVisualZ "$APP/Contents/MacOS/SonicVisualZ"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Shaders "$APP/Contents/Resources/Shaders"
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

# Sign with a development certificate when there is one, so macOS remembers the audio
# permission between rebuilds. Falls back to an ad-hoc signature.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')}"
if [ -z "$IDENTITY" ] || ! codesign --force --sign "$IDENTITY" "$APP" >/dev/null 2>&1; then
    codesign --force --sign - "$APP" >/dev/null 2>&1
fi

echo "Built $APP"
