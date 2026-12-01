#!/bin/sh
# Builds build/DynamicNotch.app (an .app bundle is required for the Automation permission prompt).
set -e
cd "$(dirname "$0")"
swift build -c release
APP=build/DynamicNotch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/DynamicNotch "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
codesign --force --sign - "$APP"
echo "Built $APP"
