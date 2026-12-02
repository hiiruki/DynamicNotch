#!/bin/sh
# Writes build/appcast.xml, the Sparkle update feed for build/DynamicNotch-<version>.dmg (run ./package.sh first).
# Signs with $SPARKLE_PRIVATE_KEY when set (CI), else with the login Keychain key (account "dynamicnotch").
# build/release-notes.md, if present, becomes the update's release notes.
set -e
cd "$(dirname "$0")"
VERSION=$(cat version.txt)
BIN=.build/artifacts/sparkle/Sparkle/bin
URL="${DOWNLOAD_URL_PREFIX:-https://github.com/hiiruki/DynamicNotch/releases/download/v$VERSION/}"
UPDATES=build/updates
rm -rf "$UPDATES" build/appcast.xml # generate_appcast merges into an existing feed; start fresh
mkdir -p "$UPDATES"
cp "build/DynamicNotch-$VERSION.dmg" "$UPDATES/"
if [ -f build/release-notes.md ]; then cp build/release-notes.md "$UPDATES/DynamicNotch-$VERSION.md"; fi
if [ -n "$SPARKLE_PRIVATE_KEY" ]; then
    echo "$SPARKLE_PRIVATE_KEY" | "$BIN/generate_appcast" --ed-key-file - --embed-release-notes --download-url-prefix "$URL" -o build/appcast.xml "$UPDATES"
else
    "$BIN/generate_appcast" --account dynamicnotch --embed-release-notes --download-url-prefix "$URL" -o build/appcast.xml "$UPDATES"
fi
rm -rf "$UPDATES"
echo "Wrote build/appcast.xml"
