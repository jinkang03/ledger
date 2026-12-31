#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ios="${1:-../ios/Ledger3.2.1/Ledger}"
work="$(mktemp -d /tmp/ledger-exchange.XXXXXXXX)"
trap 'rm -rf "$work"' EXIT
compile() {
    local name=$1 src=$2; shift 2
    # Extract the two top-level input helpers shared by the engine and the UI.
    {
        echo 'import Foundation'
        sed -n '/^func showInput(/,/^}/p' "$src/Features/PlanViews.swift"
        sed -n '/^func strictNonNegativeCents(/,/^}/p' "$src/Features/Assets/AssetsTools.swift"
    } > "$work/$name-input.swift"
    xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -whole-module-optimization -num-threads 2 "$@" "$work/$name-input.swift" Checks/Exchange.swift -o "$work/$name"
}
compile ios "$ios" "$ios/Models/LedgerModels.swift" "$ios/Store/"{LedgerStore,XlsxCodec}.swift "$ios/Engine/"{IncomePlan,FinancePlan,LedgerCalculator}.swift
compile mac LedgerMac LedgerMac/Core/*.swift
"$work/ios" "$work" send
"$work/mac" "$work" reply
"$work/ios" "$work" verify
