#!/bin/zsh
# Builds QuadrantFocus.app into ./build and signs it for this Mac only.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="build/QuadrantFocus.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/QuadrantFocus "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"

echo "Built $APP"
