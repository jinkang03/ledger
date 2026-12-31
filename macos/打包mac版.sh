#!/bin/bash
# 构建正式版，不读写用户账本。使用本机临时签名，不申请证书。
set -euo pipefail
cd "$(dirname "$0")"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' LedgerMac/Resources/Info.plist)"
WORK="$(mktemp -d "$PWD/.ledger-build.XXXXXXXX")"
trap 'rm -rf "$WORK"' EXIT
OUTPUT="$WORK/dist"
mkdir "$OUTPUT"
CACHE="${LEDGER_MAC_BUILD_CACHE:-$WORK/objects}"
mkdir -p "$CACHE"
files=()
while IFS= read -r -d '' file; do files+=("$file"); done < <(find LedgerMac -name "*.swift" -print0 | sort -z)
compile_one() {
    local arch="$1"
    echo "$(date '+%H:%M:%S') 正在编译 $arch"
    obj="$CACHE/$arch"
    mkdir -p "$obj"
    xcrun python3 - "$obj" "${files[@]}" <<'PY'
import json, os, sys
base = sys.argv[1]
mapping = {"":{"swift-dependencies":os.path.join(base,"master.swiftdeps")}}
for path in sys.argv[2:]:
    name = os.path.join(base,path.replace("/","_"))
    mapping[path]={"object":name+".o", "dependencies":name+".d", "swift-dependencies":name+".swiftdeps"}
with open(os.path.join(base,"output.json"),"w") as f:
    json.dump(mapping,f)
PY
    xcrun swiftc -Osize -j 4 -enable-batch-mode -incremental -output-file-map "$obj/output.json" \
        -swift-version 6 -warnings-as-errors -strict-concurrency=complete \
        -target "$arch-apple-macos15.0" -sdk "$SDK" -module-name LedgerMac \
        "${files[@]}" -o "$WORK/LedgerMac-$arch"
}
compile_one x86_64 &
intel=$!
compile_one arm64 &
silicon=$!
failed=0
wait "$intel" || failed=1
wait "$silicon" || failed=1
if [[ "$failed" -ne 0 ]]; then exit 1; fi
xcrun lipo -create "$WORK/LedgerMac-x86_64" "$WORK/LedgerMac-arm64" -output "$WORK/LedgerMac-Universal"
package_one() {
    local name="$1" folder="$WORK/stage-$1" binary="$WORK/LedgerMac-$2"
    local app="$folder/记账.app" image="$OUTPUT/记账-$VERSION-macOS-$name.dmg"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp "$binary" "$app/Contents/MacOS/LedgerMac"
    cp LedgerMac/Resources/Info.plist "$app/Contents/"
    cp LedgerMac/Resources/{AppIcon.icns,Planner.js} "$app/Contents/Resources/"
    printf 'APPL????' > "$app/Contents/PkgInfo"
    plutil -lint "$app/Contents/Info.plist"
    codesign --force --sign - --timestamp=none "$app"
    codesign --verify --deep --strict "$app"
    xcrun lipo -archs "$app/Contents/MacOS/LedgerMac"
    ln -s /Applications "$folder/Applications"
    hdiutil create -volname "记账 $VERSION ($name)" -srcfolder "$folder" -format UDZO "$image" >/dev/null
    hdiutil verify "$image" >/dev/null
}
package_one Intel-x64 x86_64
package_one AppleSilicon-arm64 arm64
package_one Universal Universal
mv "$WORK/stage-Universal/记账.app" "$OUTPUT/"
(cd "$OUTPUT" && shasum -a 256 *.dmg > SHA256SUMS.txt)
mkdir -p dist
if [[ -e dist/记账.app ]]; then
  if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' dist/记账.app/Contents/Info.plist)" != local.jizhang.ledger.mac ]]; then
      echo "dist/记账.app 不是本项目生成的应用，请移出后再试。" >&2; exit 1
  fi
  mv dist/记账.app "$WORK/previous.app"
fi
if ! mv "$OUTPUT/记账.app" dist/; then
  if [[ -d "$WORK/previous.app" ]]; then mv "$WORK/previous.app" dist/记账.app; fi
  exit 1
fi
mv "$OUTPUT/"*.dmg "$OUTPUT/SHA256SUMS.txt" dist/
echo "$(date '+%H:%M:%S') 已完成，见 $PWD/dist"

