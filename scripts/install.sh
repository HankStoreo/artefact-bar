#!/bin/sh
# make install: copy the app to ~/Applications, start it at login, and schedule the sync.
# Schedule: weekdays, every 2 hours from 08:00 to 20:00. Change HOURS/DAYS to suit.
# Everything is built, copied and checked in a staging folder first; the running install is only
# stopped and replaced once that has all worked, so a failed build or a bad plist leaves it as it was.
set -eu
cd "$(dirname "$0")/.."
HOURS="8 10 12 14 16 18 20"
DAYS="1 2 3 4 5"   # launchd: 0 and 7 are Sunday
APP_DIR="$HOME/Applications/ArtefactBar.app"
SUPPORT="$HOME/Library/Application Support/artefact-bar"
AGENTS="$HOME/Library/LaunchAgents"
LOGS="$HOME/Library/Logs"
APP_LABEL=local.artefact-bar.app
SYNC_LABEL=local.artefact-bar.sync

# Install only a committed build, so the running app names the commit it came from.
if [ -n "$(git status --porcelain)" ]; then
  echo "install: uncommitted changes; commit them first (make dev runs a dirty tree)" >&2
  exit 1
fi

# 1. Prepare: build, stage the app and the plists, check them. Nothing installed is touched.
STAGE=$(mktemp -d "${TMPDIR:-/tmp}/artefact-bar-install.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
scripts/build-app.sh
cp -R build/ArtefactBar.app "$STAGE/ArtefactBar.app"
[ -x "$STAGE/ArtefactBar.app/Contents/MacOS/ArtefactBar" ] && [ -x "$STAGE/ArtefactBar.app/Contents/MacOS/artefact-bar-sync" ] \
  || { echo "install: the built app is incomplete" >&2; exit 1; }
scripts/launchd-plists.sh "$STAGE/agents" "$APP_DIR" "$LOGS" "$DAYS" "$HOURS"

# 2. Replace: stop the old agents, swap in the staged app and plists, start the new agents.
mkdir -p "$HOME/Applications" "$SUPPORT/sync" "$AGENTS" "$LOGS"
launchctl bootout "gui/$(id -u)/$APP_LABEL" 2>/dev/null || true
launchctl bootout "gui/$(id -u)/$SYNC_LABEL" 2>/dev/null || true
rm -rf "$APP_DIR.old"
[ -e "$APP_DIR" ] && mv "$APP_DIR" "$APP_DIR.old"
mv "$STAGE/ArtefactBar.app" "$APP_DIR"
rm -rf "$APP_DIR.old"
mv -f "$STAGE/agents/$APP_LABEL.plist" "$AGENTS/$APP_LABEL.plist"
mv -f "$STAGE/agents/$SYNC_LABEL.plist" "$AGENTS/$SYNC_LABEL.plist"
# No categories are installed: a big enough library gets suggestions after its first sync.
launchctl bootstrap "gui/$(id -u)" "$AGENTS/$APP_LABEL.plist"
launchctl bootstrap "gui/$(id -u)" "$AGENTS/$SYNC_LABEL.plist"
times=$(for h in $HOURS; do printf "%02d:00 " "$h"; done)
echo "install: app at $APP_DIR, starts at login; sync runs on days $DAYS (1 = Monday) at $times"
echo "install: one-time step: Claude Code must trust the sync folder. Run:"
echo "  cd \"$SUPPORT/sync\" && claude"
echo "and accept the trust prompt, then /exit. After that, Refresh in the panel runs a sync."
