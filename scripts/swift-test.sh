#!/bin/sh
# Run `swift test` (or, with `build` first, `swift build --build-tests`) with warnings as errors
# and Swift Testing on the search path. Command Line Tools ship the framework but not where
# SwiftPM looks for it. Extra arguments pass through.
set -eu
cd "$(dirname "$0")/.."
DEV=$(xcode-select -p)
F=$DEV/Library/Developer/Frameworks
L=$DEV/Library/Developer/usr/lib
[ -d "$F/Testing.framework" ] || F=$DEV/Platforms/MacOSX.platform/Developer/Library/Frameworks
if [ "${1:-}" = build ]; then shift; set -- build --build-tests "$@"; else set -- test "$@"; fi
exec swift "$@" -Xswiftc -warnings-as-errors \
  -Xswiftc -F"$F" -Xlinker -F"$F" -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L"
