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
# version.txt (maintained by release-please) is the single source of the version; the build number is the
# commit count, so every release build gets a higher one.
plutil -replace CFBundleShortVersionString -string "$(cat version.txt)" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD 2>/dev/null || echo 1)" "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"
