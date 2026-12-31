#!/bin/bash
# Launch a separate Window scene with test fixtures. No other application's window receives events.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d /tmp/ledger-toolbar.XXXXXXXX)"
trap 'rm -rf "$work"' EXIT
export LEDGER_TEST_ROOT="$work/data" LEDGER_TEST_PLANNER="$PWD/LedgerMac/Resources/Planner.js"
export CFFIXED_USER_HOME="$work/home"
mkdir -p "$LEDGER_TEST_ROOT" "$CFFIXED_USER_HOME"
build="$work/build"
if [[ -n "${LEDGER_TEST_BUILD:-}" ]]; then build="$LEDGER_TEST_BUILD"; fi
if [[ ! -d "$build/debug/LedgerMac.build" ]]; then
    xcrun swift build -j 4 --scratch-path "$build" --build-tests
fi
mkdir -p "$work/Check.app/Contents/MacOS"
cp LedgerMac/Resources/Info.plist "$work/Check.app/Contents/"
plutil -remove CFBundleDocumentTypes "$work/Check.app/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "账本工具栏测试" "$work/Check.app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string local.ledger.test.toolbar "$work/Check.app/Contents/Info.plist"
xcrun swiftc -module-name ToolbarTest -target "$(uname -m)-apple-macos15.0" -swift-version 6 -warnings-as-errors -parse-as-library \
    -I "$build/debug/Modules" Checks/ToolbarCheck.swift "$build/debug/LedgerMac.build/"*.swift.o -o "$work/Check.app/Contents/MacOS/LedgerMac"
mkdir -p "$work/Check.app/Contents/Resources"
cp Checks/mac23.json "$work/Check.app/Contents/Resources/"
codesign --force --sign - "$work/Check.app"
open -n -W --stdout "$work/ui.out" --stderr "$work/ui.err" \
    --env "CFFIXED_USER_HOME=$CFFIXED_USER_HOME" --env "LEDGER_TEST_ROOT=$LEDGER_TEST_ROOT" \
    --env "LEDGER_TEST_PLANNER=$LEDGER_TEST_PLANNER" "$work/Check.app" \
    --args -ApplePersistenceIgnoreState YES -AppleLanguages "(zh-Hans)"
cat "$work/ui.err" "$work/ui.out"
grep -q "PASS native toolbar" "$work/ui.out"
