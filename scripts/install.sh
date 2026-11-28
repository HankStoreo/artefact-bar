#!/bin/sh
# make install: copy the app to ~/Applications, start it at login, and schedule the sync.
# Schedule: weekdays, every 2 hours from 08:00 to 20:00. Change HOURS/DAYS to suit.
set -eu
cd "$(dirname "$0")/.."
HOURS="8 10 12 14 16 18 20"
DAYS="1 2 3 4 5"   # launchd: 0 and 7 are Sunday
APP_DIR="$HOME/Applications/ArtefactBar.app"
SUPPORT="$HOME/Library/Application Support/artefact-bar"
AGENTS="$HOME/Library/LaunchAgents"
APP_LABEL=local.artefact-bar.app
SYNC_LABEL=local.artefact-bar.sync

# Install only a committed build, so the running app names the commit it came from.
if [ -n "$(git status --porcelain)" ]; then
  echo "install: uncommitted changes; commit them first (make dev runs a dirty tree)" >&2
  exit 1
fi
scripts/build-app.sh
mkdir -p "$HOME/Applications" "$SUPPORT/sync" "$AGENTS" "$HOME/Library/Logs"
launchctl bootout "gui/$(id -u)/$APP_LABEL" 2>/dev/null || true
launchctl bootout "gui/$(id -u)/$SYNC_LABEL" 2>/dev/null || true
rm -rf "$APP_DIR"
cp -R build/ArtefactBar.app "$APP_DIR"
# No categories are installed: a big enough library gets suggestions after its first sync.

intervals=""
for d in $DAYS; do for h in $HOURS; do
  intervals="$intervals<dict><key>Weekday</key><integer>$d</integer><key>Hour</key><integer>$h</integer><key>Minute</key><integer>0</integer></dict>"
done; done

cat > "$AGENTS/$APP_LABEL.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$APP_LABEL</string>
  <key>ProgramArguments</key><array><string>$APP_DIR/Contents/MacOS/ArtefactBar</string></array>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/artefact-bar.log</string>
</dict></plist>
PLIST
cat > "$AGENTS/$SYNC_LABEL.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$SYNC_LABEL</string>
  <key>ProgramArguments</key><array><string>$APP_DIR/Contents/MacOS/artefact-bar-sync</string></array>
  <key>StartCalendarInterval</key><array>$intervals</array>
  <key>ProcessType</key><string>Background</string>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/artefact-bar-sync.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/artefact-bar-sync.log</string>
</dict></plist>
PLIST
plutil -lint "$AGENTS/$APP_LABEL.plist" "$AGENTS/$SYNC_LABEL.plist" >/dev/null
launchctl bootstrap "gui/$(id -u)" "$AGENTS/$APP_LABEL.plist"
launchctl bootstrap "gui/$(id -u)" "$AGENTS/$SYNC_LABEL.plist"
times=$(for h in $HOURS; do printf "%02d:00 " "$h"; done)
echo "install: app at $APP_DIR, starts at login; sync runs on days $DAYS (1 = Monday) at $times"
echo "install: one-time step: Claude Code must trust the sync folder. Run:"
echo "  cd \"$SUPPORT/sync\" && claude"
echo "and accept the trust prompt, then /exit. After that, Refresh in the panel runs a sync."
