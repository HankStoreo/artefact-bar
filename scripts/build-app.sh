#!/bin/sh
# Build build/ArtefactBar.app: the menu bar app with artefact-bar-sync beside it (the Refresh button
# runs it from there). Release build, ad hoc signed. Command Line Tools only.
set -eu
cd "$(dirname "$0")/.."
VERSION=0.1.1
# The build carries the commit it came from; "-dirty" marks uncommitted changes.
BUILD=$(git describe --always --dirty 2>/dev/null || echo unknown)
swift build -c release --product ArtefactBar >/dev/null
swift build -c release --product artefact-bar-sync >/dev/null
BIN=$(swift build -c release --show-bin-path)
APP=build/ArtefactBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/ArtefactBar" "$BIN/artefact-bar-sync" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.artefact-bar</string>
  <key>CFBundleName</key><string>ArtefactBar</string>
  <key>CFBundleExecutable</key><string>ArtefactBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP/Contents/MacOS/artefact-bar-sync" >/dev/null 2>&1
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "build-app: $APP ($VERSION, $BUILD)"
