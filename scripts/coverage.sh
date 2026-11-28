#!/bin/sh
# Coverage ratchet. Runs the tests with coverage and compares the line coverage of
# everything under Sources/ (tests and build output excluded) with the floor in coverage-floor.txt.
#   coverage.sh          fail if coverage is below the floor
#   coverage.sh update   raise the floor to today's figure (it never goes down)
set -eu
cd "$(dirname "$0")/.."
scripts/swift-test.sh --enable-code-coverage --quiet --skip IntegrationTests >/dev/null
data=$(swift test --show-codecov-path | sed 's/\.json$/.profdata/')
data=$(dirname "$data")/default.profdata
bin=$(swift build --show-bin-path)/artefact-barPackageTests.xctest/Contents/MacOS/artefact-barPackageTests
pct=$(xcrun llvm-cov report "$bin" -instr-profile "$data" -ignore-filename-regex '(Tests/|\.build/|main\.swift$)' 2>/dev/null \
  | awk '/^TOTAL/ {gsub("%","",$10); print $10}')
floor=$(cat coverage-floor.txt)
echo "coverage: Sources/ line coverage ${pct}% (floor ${floor}%)"
if [ "${1:-}" = update ]; then
  if awk "BEGIN {exit !($pct > $floor)}"; then echo "$pct" > coverage-floor.txt; echo "coverage: floor raised to $pct%"; fi
  exit 0
fi
awk "BEGIN {exit !($pct >= $floor)}" || { echo "coverage: below the floor" >&2; exit 1; }
