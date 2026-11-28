#!/bin/sh
# Checks commit messages with the same rules as the commit-msg hook (Conventional Commits,
# no AI attribution). Used by CI; also handy locally.
#   scripts/check-messages.sh --history   every non-merge commit reachable from HEAD
#   scripts/check-messages.sh -           a pull request title and body, from stdin
set -eu
cd "$(dirname "$0")/.."
swift build --product commit-msg >/dev/null
tool=$(swift build --product commit-msg --show-bin-path)/commit-msg
msg=$(mktemp)
trap 'rm -f "$msg"' EXIT
case "${1:-}" in
  --history)
    bad=0
    for sha in $(git rev-list --no-merges HEAD); do
      git log -1 --format=%B "$sha" > "$msg"
      "$tool" "$msg" || { echo "  in commit $sha" >&2; bad=1; }
    done
    exit $bad ;;
  -)
    cat > "$msg"
    "$tool" "$msg" ;;
  *)
    echo "usage: check-messages.sh --history | -" >&2
    exit 2 ;;
esac
