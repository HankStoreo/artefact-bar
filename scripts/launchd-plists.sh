#!/bin/sh
# Writes and checks the two launchd plists that `make install` installs, into a staging folder.
#   scripts/launchd-plists.sh <out-dir> <app-dir> <log-dir> "<weekdays>" "<hours>"
# Values go in through plutil, never through a text template, so paths with spaces, &, < or
# quotes come out as proper plist strings. Exits non-zero, having written nothing usable, if any
# value is missing or bad or either plist fails plutil -lint. It touches nothing outside <out-dir>.
set -eu
[ "$#" -eq 5 ] || { echo "usage: $0 <out-dir> <app-dir> <log-dir> <weekdays> <hours>" >&2; exit 2; }
OUT=$1 APP_DIR=$2 LOGS=$3 DAYS=$4 HOURS=$5
APP_LABEL=local.artefact-bar.app
SYNC_LABEL=local.artefact-bar.sync

for v in $DAYS; do case $v in ''|*[!0-9]*) echo "launchd-plists: bad weekday '$v'" >&2; exit 2;; esac
  [ "$v" -le 7 ] || { echo "launchd-plists: bad weekday '$v'" >&2; exit 2; }; done
for v in $HOURS; do case $v in ''|*[!0-9]*) echo "launchd-plists: bad hour '$v'" >&2; exit 2;; esac
  [ "$v" -le 23 ] || { echo "launchd-plists: bad hour '$v'" >&2; exit 2; }; done
[ -n "$DAYS" ] && [ -n "$HOURS" ] || { echo "launchd-plists: no schedule" >&2; exit 2; }
case $APP_DIR in /*) ;; *) echo "launchd-plists: app dir must be absolute" >&2; exit 2;; esac
case $LOGS in /*) ;; *) echo "launchd-plists: log dir must be absolute" >&2; exit 2;; esac

mkdir -p "$OUT"
app="$OUT/$APP_LABEL.plist"
sync="$OUT/$SYNC_LABEL.plist"
rm -f "$app" "$sync"

plutil -create xml1 "$app"
plutil -insert Label -string "$APP_LABEL" "$app"
plutil -insert ProgramArguments -array "$app"
plutil -insert ProgramArguments.0 -string "$APP_DIR/Contents/MacOS/ArtefactBar" "$app"
plutil -insert RunAtLoad -bool YES "$app"
plutil -insert ProcessType -string Interactive "$app"
plutil -insert StandardErrorPath -string "$LOGS/artefact-bar.log" "$app"

plutil -create xml1 "$sync"
plutil -insert Label -string "$SYNC_LABEL" "$sync"
plutil -insert ProgramArguments -array "$sync"
plutil -insert ProgramArguments.0 -string "$APP_DIR/Contents/MacOS/artefact-bar-sync" "$sync"
plutil -insert StartCalendarInterval -array "$sync"
i=0
for d in $DAYS; do for h in $HOURS; do
  plutil -insert "StartCalendarInterval.$i" -dictionary "$sync"
  plutil -insert "StartCalendarInterval.$i.Weekday" -integer "$d" "$sync"
  plutil -insert "StartCalendarInterval.$i.Hour" -integer "$h" "$sync"
  plutil -insert "StartCalendarInterval.$i.Minute" -integer 0 "$sync"
  i=$((i + 1))
done; done
plutil -insert ProcessType -string Background "$sync"
plutil -insert StandardOutPath -string "$LOGS/artefact-bar-sync.log" "$sync"
plutil -insert StandardErrorPath -string "$LOGS/artefact-bar-sync.log" "$sync"

plutil -lint "$app" "$sync" >/dev/null
