#!/bin/sh
# Packages build/DynamicNotch.app (run ./build.sh first) into build/DynamicNotch-<version>.dmg,
# with an Applications shortcut to drag the app onto.
set -e
cd "$(dirname "$0")"
VERSION=$(cat version.txt)
STAGING=build/dmg
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R build/DynamicNotch.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "Dynamic Notch" -srcfolder "$STAGING" -ov -format UDZO "build/DynamicNotch-$VERSION.dmg"
rm -rf "$STAGING"
echo "Packaged build/DynamicNotch-$VERSION.dmg"
