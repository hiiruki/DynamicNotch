#!/bin/sh
# Builds build/DynamicNotch.app (an .app bundle is required for the Automation permission prompt).
set -e
cd "$(dirname "$0")"
# The SwiftLint build plugin needs SourceKit; with only the Command Line Tools installed it has to be told where they are.
export TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-$(xcode-select -p)}"
swift build -c release
APP=build/DynamicNotch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp .build/release/DynamicNotch "$APP/Contents/MacOS/"
# SwiftPM links Sparkle through @rpath but only adds toolchain rpaths, so add one for the bundled framework.
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/DynamicNotch"
ditto .build/release/Sparkle.framework "$APP/Contents/Frameworks/Sparkle.framework"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$APP/Contents/Resources/Sparkle-LICENSE.txt" # MIT requires shipping the notice
cp Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# version.txt (maintained by release-please) is the single source of the version; the build number is the
# commit count, so every release build gets a higher one.
plutil -replace CFBundleShortVersionString -string "$(cat version.txt)" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD 2>/dev/null || echo 1)" "$APP/Contents/Info.plist"
# A stable signing identity keeps macOS permissions (Bluetooth, location, Automation, audio) across updates: ad-hoc
# signatures change with every build, so macOS treats each build as a new app and asks again. CI sets
# CODESIGN_IDENTITY and must have it; elsewhere the self-signed certificate is used if installed, else ad-hoc.
if [ -n "$CODESIGN_IDENTITY" ]; then
    IDENTITY=$CODESIGN_IDENTITY
elif security find-certificate -c "Dynamic Notch Self-Signed" >/dev/null 2>&1; then
    IDENTITY="Dynamic Notch Self-Signed"
else
    IDENTITY=-
fi
# Hardened runtime: refuses injected code (DYLD_INSERT_LIBRARIES and friends) that would otherwise run with this
# app's System Audio Recording and Automation permissions.
codesign --force --options runtime --entitlements DynamicNotch.entitlements --sign "$IDENTITY" "$APP"
echo "Built $APP"
