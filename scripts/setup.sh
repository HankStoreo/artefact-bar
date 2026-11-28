#!/bin/sh
# make setup: check the pinned Swift toolchain, fetch the pinned hook tools into .tools/
# (SHA-256 checked), and install the git hooks. Needs only GitHub release downloads.
# A version bump changes the version and every hash below together, by hand.
set -eu
cd "$(dirname "$0")/.."

# The toolchain is pinned in .swift-version (major.minor). Command Line Tools are enough.
want=$(cat .swift-version)
have=$(swift --version 2>/dev/null | sed -n 's/.*Apple Swift version \([0-9]*\.[0-9]*\).*/\1/p')
if [ "$have" != "$want" ]; then
  echo "setup: need Swift $want (Command Line Tools: xcode-select --install); found '${have:-none}'" >&2
  exit 1
fi

GITLEAKS_VERSION=8.30.1
LEFTHOOK_VERSION=2.2.2
case "$(uname -m)" in
  arm64)
    GITLEAKS_ASSET=gitleaks_${GITLEAKS_VERSION}_darwin_arm64.tar.gz
    GITLEAKS_SHA=b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5
    LEFTHOOK_ASSET=lefthook_${LEFTHOOK_VERSION}_MacOS_arm64.gz
    LEFTHOOK_SHA=aef03ff2faaf87594068ec3ab794dcc1acd8d64f2aa3109785244c8359fbf15b ;;
  x86_64)
    GITLEAKS_ASSET=gitleaks_${GITLEAKS_VERSION}_darwin_x64.tar.gz
    GITLEAKS_SHA=dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709
    LEFTHOOK_ASSET=lefthook_${LEFTHOOK_VERSION}_MacOS_x86_64.gz
    LEFTHOOK_SHA=016e560b0cc982f45df14c301509e05b5c4265655eea996495093cd0c632063a ;;
  *) echo "setup: unsupported machine $(uname -m)" >&2; exit 1 ;;
esac

fetch() { # url sha256 dest
  tmp=$(mktemp)
  curl -fsSL "$1" -o "$tmp"
  got=$(shasum -a 256 "$tmp" | cut -d' ' -f1)
  if [ "$got" != "$2" ]; then echo "setup: hash mismatch for $1" >&2; rm -f "$tmp"; exit 1; fi
  mv "$tmp" "$3"
}

mkdir -p .tools
if [ ! -x .tools/gitleaks ] || ! .tools/gitleaks version | grep -q "$GITLEAKS_VERSION"; then
  fetch "https://github.com/gitleaks/gitleaks/releases/download/v$GITLEAKS_VERSION/$GITLEAKS_ASSET" "$GITLEAKS_SHA" .tools/gitleaks.tar.gz
  tar -xzf .tools/gitleaks.tar.gz -C .tools gitleaks && rm .tools/gitleaks.tar.gz
fi
if [ ! -x .tools/lefthook ] || ! .tools/lefthook version | grep -q "$LEFTHOOK_VERSION"; then
  fetch "https://github.com/evilmartians/lefthook/releases/download/v$LEFTHOOK_VERSION/$LEFTHOOK_ASSET" "$LEFTHOOK_SHA" .tools/lefthook.gz
  gunzip -f .tools/lefthook.gz && chmod +x .tools/lefthook
fi

swift build --product commit-msg >/dev/null
# A pre-push hook you installed yourself (say, a private term guard) would be renamed away by
# lefthook and never run. Keep it as pre-push.local instead: lefthook.yml runs that file too.
hook=.git/hooks/pre-push
if [ -f "$hook" ] && ! grep -q lefthook "$hook"; then
  mv "$hook" .git/hooks/pre-push.local
  echo "setup: kept your pre-push hook as .git/hooks/pre-push.local; it still runs on push"
fi
.tools/lefthook install
# The hooks must run the pinned lefthook, not one found on PATH. lefthook.yml's `lefthook:`
# key puts .tools/lefthook ahead of PATH in each generated hook; fail if a hook lacks that route.
for hook in pre-commit commit-msg pre-push; do
  if ! grep -qF 'elif test -n ".tools/lefthook"' ".git/hooks/$hook"; then
    echo "setup: .git/hooks/$hook would not run the pinned lefthook (check the lefthook: key in lefthook.yml)" >&2
    exit 1
  fi
done
echo "setup: Swift $have, gitleaks $GITLEAKS_VERSION, lefthook $LEFTHOOK_VERSION; hooks installed"
