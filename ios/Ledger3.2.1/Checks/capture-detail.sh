#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIM_ID:?先指定新建的 Ledger-QA 模拟器 UUID}"
: "${EVIDENCE:?先指定验收证据目录}"
[[ -d "$EVIDENCE" && "$(uname -s)" == Darwin ]]
xcrun simctl list devices available | grep -F "Ledger-QA ($SIM_ID) (Booted)" >/dev/null || {
    echo "只对名为 Ledger-QA 且已启动的独立测试模拟器执行"; exit 2
}
app="$PWD/build/base/DerivedData/Build/Products/Debug-iphonesimulator/Ledger.app"
[[ -f "$app/Ledger" && -f "$app/Planner.js" ]]
get_plist_value() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Info.plist"; }
[[ "$(get_plist_value CFBundleShortVersionString)" == "3.2.4" && "$(get_plist_value CFBundleVersion)" == "15" ]]
bundle="$(get_plist_value CFBundleIdentifier)"
out="$(mktemp -d "$EVIDENCE/detail.XXXXXXXX")"
xcrun simctl install "$SIM_ID" "$app"

capture() {
 local filename="$1"
 shift
 xcrun simctl launch --terminate-running-process "$SIM_ID" "$bundle" "$@"
 sleep "${CAPTURE_WAIT:-7}"
 xcrun simctl io "$SIM_ID" screenshot "$out/$filename.png"
 for retry in 1 2 3 4; do
    [ "$(stat -f%z "$out/$filename.png")" -gt 110000 ] && break
    sleep 5
    xcrun simctl io "$SIM_ID" screenshot "$out/$filename.png"
 done
 sips -Z 860 "$out/$filename.png" --out "$out/$filename-sm.png" >/dev/null
}
capture ledger-low --qa-scenario 3 --qa-light --qa-tab ledger --qa-photo --qa-opacity 0.45
capture flow --qa-scenario flow --qa-light --qa-photo --qa-opacity 0.68
capture ledger-high --qa-scenario 3 --qa-light --qa-tab ledger --qa-photo --qa-opacity 0.92
capture sorted --qa-scenario 3 --qa-dark --qa-filter --qa-sorted --qa-photo --qa-opacity 0.60
capture filter --qa-scenario 3 --qa-light --qa-filter --qa-style systemGlass
capture hidden --qa-scenario flow --qa-dark --qa-hide --qa-photo
capture flowDark --qa-scenario flow --qa-dark --qa-style midnightFinance
capture large --qa-scenario 3 --qa-light --qa-filter --qa-photo -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL
capture system --qa-scenario 3 --qa-light --qa-tab ledger --qa-style systemGlass
capture batch --qa-scenario 3 --qa-dark --qa-tab ledger --qa-style pineMist --qa-batch
capture empty --qa-scenario empty --qa-light --qa-tab ledger --qa-style minimalPaper
capture defaultHome --qa-scenario 3 --qa-light --qa-style defaultAura
capture savings --qa-scenario manual --qa-savings --qa-light --qa-style systemGlass
capture warm --qa-scenario 3 --qa-light --qa-tab ledger --qa-style warmEditorial
capture wall --qa-scenario 3 --qa-tab ledger --qa-style frostedWallpaper --qa-opacity 0.56 --qa-light
capture focus --qa-scenario flow --qa-light --qa-focus --qa-photo
capture budget --qa-scenario 3 --qa-light --qa-tab budget --qa-style systemGlass
capture flowLarge --qa-scenario flow --qa-light --qa-style systemGlass -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL

printf '截图在 %s，请逐张检查。\n' "$out"
