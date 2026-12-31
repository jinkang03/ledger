#!/bin/bash
# 在临时用户目录启动本项目的通用安装包。需要已登录的图形桌面。
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d /tmp/ledger-launch.XXXXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library -swift-version 6 -warnings-as-errors Checks/LaunchCheck.swift -o "$work/check"
binary="$PWD/dist/记账.app/Contents/MacOS/LedgerMac"
codesign --verify --strict --deep "dist/记账.app"
"$work/check" "$binary" Checks/mac23.json
"$work/check" "$binary" Checks/mac23.json damaged

