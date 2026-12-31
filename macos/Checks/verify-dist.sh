#!/bin/bash
# 只读挂载每个安装镜像，核对版本、架构、签名和资源。
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' LedgerMac/Resources/Info.plist)"
work="$(mktemp -d /tmp/ledger-readonly.XXXXXXXX)"
mount="$work/vol"
cleanup() {
    if [[ -d "$mount/记账.app" ]]; then hdiutil detach "$mount" >/dev/null || return; fi
    rmdir "$mount" "$work" 2>/dev/null || true
}
trap cleanup EXIT
check_bundle() {
    local app="$1" arch="$2" binary="$1/Contents/MacOS/LedgerMac"
    test -x "$binary"
    codesign --verify --strict --deep --verbose=2 "$app"
    plutil -lint "$app/Contents/Info.plist"
    cmp LedgerMac/Resources/Info.plist "$app/Contents/Info.plist"
    cmp LedgerMac/Resources/Planner.js "$app/Contents/Resources/Planner.js"
    cmp LedgerMac/Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
    local slices
    slices="$(xcrun lipo -archs "$binary" | tr ' ' '\n' | sort | paste -sd ' ' -)"
    test "$slices" = "$arch"
    for part in $slices; do
        xcrun vtool -arch "$part" -show-build "$binary" | grep -E 'minos 15\.0'
    done
    echo "PASS $arch"
}
(cd dist && shasum -a 256 -c SHA256SUMS.txt)
check_bundle "dist/记账.app" "arm64 x86_64"
for name in Intel-x64 AppleSilicon-arm64 Universal; do
    case "$name" in
      Intel-x64) arch="x86_64";;
      AppleSilicon-arm64) arch="arm64";;
      Universal) arch="arm64 x86_64";;
    esac
    image="dist/记账-$version-macOS-$name.dmg"
    hdiutil verify "$image" >/dev/null
    hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$image" >/dev/null
    test "$(readlink "$mount/Applications")" = "/Applications"
    check_bundle "$mount/记账.app" "$arch"
    if [[ "$name" == Universal ]]; then cmp "$mount/记账.app/Contents/MacOS/LedgerMac" dist/记账.app/Contents/MacOS/LedgerMac; fi
    hdiutil detach "$mount" >/dev/null
done
