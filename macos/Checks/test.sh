#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(mktemp -d /tmp/ledger-mac-test.XXXXXXXX)"
trap 'rm -rf "$ROOT"' EXIT
export LEDGER_TEST_ROOT="$ROOT/data"
export LEDGER_TEST_PLANNER="$PWD/LedgerMac/Resources/Planner.js"
mkdir "$LEDGER_TEST_ROOT"
xcrun swift test -j 4 --scratch-path "${LEDGER_TEST_BUILD:-$ROOT/build}" "$@"

