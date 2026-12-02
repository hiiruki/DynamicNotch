#!/bin/sh
# Runs the unit tests (SwiftLint runs too, via the build plugin).
set -e
cd "$(dirname "$0")"
# The SwiftLint build plugin needs SourceKit; with only the Command Line Tools installed it has to be told where they are.
export TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-$(xcode-select -p)}"
# SwiftPM's swiftbuild backend sometimes emits the test module without the Swift Testing macro plugin
# ("plugin for module 'TestingMacros' not found"); pointing the compiler at it makes test builds reliable.
swift test -Xswiftc -plugin-path -Xswiftc "$(xcode-select -p)/usr/lib/swift/host/plugins/testing" "$@"
