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
out="$(mktemp -d "$EVIDENCE/overview.XXXXXXXX")"
xcrun simctl install "$SIM_ID" "$app"
capture_overview() {
    name="$1"; shift
    xcrun simctl launch --terminate-running-process "$SIM_ID" "$bundle" "$@"
    sleep "${CAPTURE_WAIT:-9}"
    xcrun simctl io "$SIM_ID" screenshot "$out/$name.png"
    test -s "$out/$name.png"
}
capture_overview 01-month-light --qa-scenario 1 --qa-light
capture_overview 02-month-dark --qa-scenario 1 --qa-dark
capture_overview 03-overdue --qa-scenario 2 --qa-light
capture_overview 04-all-modules --qa-scenario 3 --qa-light
capture_overview 05-privacy --qa-scenario 3 --qa-hide --qa-dark
capture_overview 06-settings-light --qa-scenario 1 --qa-settings --qa-style systemGlass --qa-light
capture_overview 07-settings-dark --qa-scenario 1 --qa-settings --qa-style systemGlass --qa-dark
capture_overview 08-theme-studio --qa-scenario 1 --qa-themes --qa-style systemGlass --qa-light
for theme in defaultAura frostedWallpaper minimalPaper warmEditorial midnightFinance pineMist; do
    capture_overview "09-$theme-light" --qa-scenario 1 --qa-style "$theme" --qa-light
    capture_overview "10-$theme-dark" --qa-scenario 1 --qa-style "$theme" --qa-dark
done
capture_overview flow --qa-scenario flow --qa-style frostedWallpaper --qa-light
capture_overview five --qa-scenario five --qa-dark
capture_overview flow-next --qa-scenario flow --qa-next-income --qa-light
capture_overview flow-details --qa-scenario flow --qa-expand-account --qa-light
capture_overview flow-hidden --qa-scenario flow --qa-hide --qa-light
capture_overview flow-assets --qa-scenario flow --qa-focus --qa-light
capture_overview flow-large --qa-scenario flow --qa-light -UIPreferredContentSizeCategoryName UICTContentSizeCategoryXXXL
capture_overview 11-review --qa-scenario 3 --qa-light --qa-style systemGlass
printf '截图已保存到 %s。需逐张看图。当前保留场景 3，请下滑检查后续板块。\n' "$out"
