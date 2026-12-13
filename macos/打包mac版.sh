#!/bin/bash
# 一键编译 macOS Release 成品：Intel (x86_64) + Apple Silicon (arm64) + Universal 通用版 (.app & .dmg)
set -euo pipefail
cd "$(dirname "$0")"

SDK=$(xcrun --sdk macosx --show-sdk-path)
BUILD_TMP="$PWD/build_tmp"
DIST="$PWD/dist"
rm -rf "$BUILD_TMP" "$DIST"
mkdir -p "$BUILD_TMP" "$DIST"

SWIFT_FILES=()
while IFS= read -r -d '' file; do
  SWIFT_FILES+=("$file")
done < <(find "$PWD/LedgerMac" -name "*.swift" -print0 | sort -z)

echo "==> 1/4 编译 Intel x86_64 Release 二进制（Swift 6 零警告）..."
xcrun --sdk macosx swiftc \
  -O -whole-module-optimization \
  -swift-version 6 \
  -warnings-as-errors \
  -module-name LedgerMac \
  -target x86_64-apple-macos15.0 \
  -sdk "$SDK" \
  "${SWIFT_FILES[@]}" \
  -o "$BUILD_TMP/LedgerMac-x86_64"

echo "==> 2/4 编译 Apple Silicon arm64 Release 二进制（Swift 6 零警告）..."
xcrun --sdk macosx swiftc \
  -O -whole-module-optimization \
  -swift-version 6 \
  -warnings-as-errors \
  -module-name LedgerMac \
  -target arm64-apple-macos15.0 \
  -sdk "$SDK" \
  "${SWIFT_FILES[@]}" \
  -o "$BUILD_TMP/LedgerMac-arm64"

echo "==> 3/4 合并 Universal (x86_64 + arm64) 通用二进制..."
lipo -create "$BUILD_TMP/LedgerMac-x86_64" "$BUILD_TMP/LedgerMac-arm64" -output "$BUILD_TMP/LedgerMac-universal"

make_bundle_and_dmg() {
  local bin_path="$1"
  local dmg_name="$2"
  local vol_name="$3"
  local stage="$BUILD_TMP/stage-$dmg_name"
  local app_dir="$stage/记账.app"

  mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
  cp "$bin_path" "$app_dir/Contents/MacOS/LedgerMac"
  chmod +x "$app_dir/Contents/MacOS/LedgerMac"
  cp "$PWD/LedgerMac/Resources/Info.plist" "$app_dir/Contents/Info.plist"
  cp "$PWD/LedgerMac/Resources/AppIcon.icns" "$app_dir/Contents/Resources/AppIcon.icns"
  printf 'APPL????' > "$app_dir/Contents/PkgInfo"

  # Ad-hoc signature (required on Apple Silicon arm64 and clean on Intel x64)
  codesign --force --deep --sign - "$app_dir" >/dev/null 2>&1
  codesign --verify --deep --strict "$app_dir"

  ln -s /Applications "$stage/Applications"
  hdiutil create -volname "$vol_name" -srcfolder "$stage" -ov -format UDZO "$DIST/$dmg_name" >/dev/null
}

echo "==> 4/4 打包并校验 3 个 DMG 成品..."
make_bundle_and_dmg "$BUILD_TMP/LedgerMac-x86_64" "记账-2.3-macOS-Intel-x64.dmg" "记账 2.3 (Intel x64)"
make_bundle_and_dmg "$BUILD_TMP/LedgerMac-arm64" "记账-2.3-macOS-AppleSilicon-arm64.dmg" "记账 2.3 (Apple Silicon)"
make_bundle_and_dmg "$BUILD_TMP/LedgerMac-universal" "记账-2.3-macOS-Universal.dmg" "记账 2.3 (Universal)"

# Also place an unpacked Universal 记账.app directly in dist/ for immediate double-click launch!
cp -a "$BUILD_TMP/stage-记账-2.3-macOS-Universal.dmg/记账.app" "$DIST/记账.app"

rm -rf "$BUILD_TMP"
echo "==> 全部 macOS 成品已生成在 $DIST"
ls -lh "$DIST"
