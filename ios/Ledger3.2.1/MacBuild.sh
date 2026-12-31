#!/bin/bash
# macOS /bin/bash 3.2. All products stay in this checkout. No package managers.
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:-test}
flavor=${FLAVOR:-base}
case "$flavor" in
  base) project="记账.xcodeproj" ;;
  widget) project="LedgerWidget.xcodeproj" ;;
  full) project="LedgerFull.xcodeproj" ;;
  *) echo 'FLAVOR 必须为 base、widget 或 full'; exit 2 ;;
esac
case "$mode" in preflight|test|unsigned|device|archive|all) ;; *) echo '模式 preflight / test / unsigned / device / archive / all'; exit 2 ;; esac
[[ "$(uname -s)" == Darwin ]] || { echo '需要 macOS 和完整 Xcode。'; exit 2; }
bundle=${BUNDLE_ID:-local.jizhang.ledger}
[[ $bundle =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || { echo 'BUNDLE_ID 格式错误';exit 2; }
run="$PWD/build/$flavor/$(date +%Y%m%d-%H%M%S)-$$"
dd="$PWD/build/$flavor/DerivedData"
if [[ $mode == unsigned ]]; then dd="$PWD/build/$flavor/ReleaseDerivedData"; fi
mkdir -p "$run"
echo "输出 $run"
exec > >(tee "$run/session.log") 2>&1
trap 'echo "失败，行号 ${LINENO}，日志 $run/session.log。请先修复第一条 error 再重跑。"' ERR
echo "模式 $mode · 版本 $flavor · 主包 $bundle"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
xcrun swiftc -version
if [[ $flavor == full ]]; then xcrun --sdk watchos --show-sdk-version; fi
[[ -s Ledger/Engine/Planner.js ]] || { echo '缺少 Planner.js';exit 3; }
for f in "$project/project.pbxproj" Ledger/Info.plist Ledger/PrivacyInfo.xcprivacy Companions/Widget/Info.plist ExportOptions.plist; do
  plutil -lint "$f"
done
xcodebuild -list -project "$project"
for tree in Ledger LedgerTests Companions; do
  find "$tree" -name '*.swift' -print0 | xargs -0 xcrun swiftc -frontend -parse
done
if command -v node >/dev/null 2>&1 && node -e 'process.exit(Number(process.versions.node.split(".")[0])>=20?0:1)'; then
  node --test --test-reporter=spec Checks/plan.test.cjs Checks/portal.test.cjs
  node Checks/period-matrix.cjs
  node Checks/payday-matrix.cjs
  node Checks/structure.cjs
else
  echo "没有 Node 20+，跳过可选的跨平台复测。Xcode 测试仍会执行。"
fi
args=(-jobs "${BUILD_JOBS:-2}" -project "$project" -scheme "记账" -derivedDataPath "$dd" LEDGER_BUNDLE_ID="$bundle")
if [[ $mode == preflight ]]; then
  xcodebuild "${args[@]}" -showdestinations
  echo '预检结束，尚未编译。'; exit 0
fi
if [[ $mode == test || $mode == all ]]; then
  sim=${SIM_ID:-}
  if [[ -z "$sim" ]]; then
    xcodebuild "${args[@]}" -showdestinations > "$run/destinations.txt"
    sim=$(awk '/Available destinations/{ok=1} /Ineligible destinations/{ok=0} ok && /platform:iOS Simulator/ && /name:iPhone/ && /id:[A-Fa-f0-9-]+,/ { match($0,/id:[A-Fa-f0-9-]+,/);print substr($0,RSTART+3,RLENGTH-4);exit }' "$run/destinations.txt")
  fi
  [[ -n "$sim" ]] || { echo "没有匹配的 iOS 26+ iPhone 模拟器，请设置 SIM_ID 或在 Xcode 下载运行时"; exit 3; }
  echo "模拟器 $sim"
  xcodebuild "${args[@]}" -configuration Debug -destination "platform=iOS Simulator,id=$sim" \
    -parallel-testing-enabled NO -resultBundlePath "$run/Tests.xcresult" test | tee "$run/tests.log"
  grep -Fq '** TEST SUCCEEDED **' "$run/tests.log" || { echo '未确认测试成功';exit 4; }
  xcrun xcresulttool get test-results summary --path "$run/Tests.xcresult" > "$run/test-summary.json"
  /usr/bin/python3 - "$run/test-summary.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1], encoding="utf-8"))
passed = s.get("passedTests", 0)
failed = s.get("failedTests", -1)
skipped = s.get("skippedTests", -1)
result = s.get("result", "")
print(f"xcresult 核验：result={result}, passed={passed}, failed={failed}, skipped={skipped}")
if result != "Passed" or failed != 0 or skipped != 0 or passed < 158:
    sys.exit("未通过至少 158 项 XCTest 零失败零跳过核验，禁止放行。")
PY
  if [[ $mode == test ]]; then echo "通过，结果 $run/Tests.xcresult"; exit 0; fi
fi
if [[ $mode == all ]]; then mode=unsigned; fi
sign=()
if [[ $mode == unsigned ]]; then
  sign=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO)
else
  team=${TEAM_ID:-}
  [[ $team =~ ^[A-Z0-9]{10}$ ]] || { echo '请在本机设置正确的 10 位 TEAM_ID';exit 2; }
  sign=("DEVELOPMENT_TEAM=$team" CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates)
fi
if [[ $mode == archive ]]; then
  xcodebuild "${args[@]}" -configuration Release -destination 'generic/platform=iOS' \
    -archivePath "$run/Ledger.xcarchive" "${sign[@]}" archive
  cp ExportOptions.plist "$run/ExportOptions.plist"
  /usr/libexec/PlistBuddy -c "Add :teamID string $team" "$run/ExportOptions.plist"
  xcodebuild -exportArchive -archivePath "$run/Ledger.xcarchive" -exportOptionsPlist "$run/ExportOptions.plist" \
    -exportPath "$run/export" -allowProvisioningUpdates
  ipa=$(find "$run/export" -maxdepth 1 -name '*.ipa' -print -quit)
  [[ -n "$ipa" ]] || { echo '未导出 IPA';exit 4; }
else
  xcodebuild "${args[@]}" -configuration Release -destination "generic/platform=iOS" \
    "CONFIGURATION_BUILD_DIR=$run/products" "${sign[@]}" build
  app="$run/products/Ledger.app"
  [[ -d "$app" ]] || { echo "未找到 $app";exit 4; }
  if [[ $mode == device ]]; then
    codesign -v --deep --strict "$app"
    [[ -f "$app/embedded.mobileprovision" ]] || { echo '缺少开发描述文件';exit 4; }
  fi
  mkdir -p "$run/Payload"
  ditto "$app" "$run/Payload/Ledger.app"
  ipa="$run/Ledger-3.2.4-15-$flavor-$mode.ipa"
  (cd "$run" && COPYFILE_DISABLE=1 /usr/bin/zip -qry "$ipa" Payload)
fi
unzip -tq "$ipa"
mkdir -p "$run/inspection"
ditto -x -k "$ipa" "$run/inspection"
app="$run/inspection/Payload/Ledger.app"
[[ -f "$app/Planner.js" && -f "$app/Ledger" ]] || { echo '资源或程序文件缺失';exit 5; }
plist="$app/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")" == "3.2.4" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")" == "15" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")" == "$bundle" ]]
if find "$app" \( -iname 'ledger.json' -o -iname 'seed-ledger.json' -o -iname '*.mobileconfig' -o -iname '*.p12' \) -print | grep -q . ; then
  echo '检测到禁止附带的私人文件，停止交付';exit 5
fi
if [[ $flavor != base ]]; then
  [[ -d "$app/PlugIns/QuickWidget.appex" ]] || { echo '缺小组件';exit 5; }
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/PlugIns/QuickWidget.appex/Info.plist")" == "$bundle.quick" ]]
fi
if [[ $flavor == full ]]; then
  watch="$app/Watch/LedgerWatch.app"
  [[ -d "$watch" ]] || { echo '缺手表应用';exit 5; }
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :WKCompanionAppBundleIdentifier' "$watch/Info.plist")" == "$bundle" ]]
fi
if [[ $mode != unsigned ]]; then
  codesign -v --deep --strict "$app"
  [[ -s "$app/embedded.mobileprovision" ]]
else
  echo "未签名 IPA，必须完成签名后才可安装。"
fi
shasum -a 256 "$ipa" | tee "$run/SHA256.txt"
echo "已生成 $ipa"
