#!/bin/bash
# 在 Mac 上归档可自签名安装的开发版 IPA（纯 SwiftUI 原生 iOS 工程，无需依赖 windows/web）。
# 用法：先在 Xcode 中登录自己的 Apple ID，再执行：
#   TEAM_ID=你的10位TeamID bash 导出ipa.sh
# 免费 Apple ID 可直接安装到自己的 iPhone（描述文件约 7 天过期，重签即可，本地账本数据不受影响）。
set -euo pipefail
cd "$(dirname "$0")"
if [[ -z "${TEAM_ID:-}" ]]; then
  echo "缺少 TEAM_ID。打开 记账.xcodeproj 选择 Ledger 目标的 Signing Team，或运行："
  echo "  TEAM_ID=你的TeamID bash 导出ipa.sh"
  exit 1
fi
mkdir -p build
cp ExportOptions.plist build/ExportOptions.plist
if /usr/libexec/PlistBuddy -c "Print :teamID" build/ExportOptions.plist >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c "Set :teamID $TEAM_ID" build/ExportOptions.plist
else
  /usr/libexec/PlistBuddy -c "Add :teamID string $TEAM_ID" build/ExportOptions.plist
fi
xcodebuild \
  -project "记账.xcodeproj" \
  -scheme "记账" \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$PWD/build/记账.xcarchive" \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Automatic \
  archive
xcodebuild \
  -exportArchive \
  -archivePath "$PWD/build/记账.xcarchive" \
  -exportPath "$PWD/build/ipa" \
  -exportOptionsPlist "$PWD/build/ExportOptions.plist"
echo "IPA 已导出至 build/ipa"
