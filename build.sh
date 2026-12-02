#!/bin/sh
# Builds build/DynamicNotch.app (an .app bundle is required for the Automation permission prompt).
set -e
cd "$(dirname "$0")"
# The SwiftLint build plugin needs SourceKit; with only the Command Line Tools installed it has to be told where they are.
export TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-$(xcode-select -p)}"
swift build -c release
APP=build/DynamicNotch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/DynamicNotch "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
echo "Built $APP"
