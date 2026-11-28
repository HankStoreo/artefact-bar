#!/bin/sh
# make uninstall: stop and remove the app and the sync schedule. Leaves your manifest and config.
set -eu
for label in local.artefact-bar.app local.artefact-bar.sync; do
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/$label.plist"
done
rm -rf "$HOME/Applications/ArtefactBar.app"
echo "uninstall: removed; your files in ~/Library/Application Support/artefact-bar are kept"
