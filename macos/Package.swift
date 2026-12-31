// swift-tools-version: 6.0
import PackageDescription

// 仅供隔离回归测试。安装包由打包mac版.sh 使用正式入口和资源生成。
let package = Package(
    name: "LedgerMacReview", platforms: [.macOS(.v15)],
    targets: [
        .target(name: "LedgerMac", path: "LedgerMac", exclude: ["Resources", "App/LedgerMacApp.swift"],
                swiftSettings: [.define("LEDGER_TESTING")]),
        .testTarget(name: "LedgerMacTests", dependencies: ["LedgerMac"], path: "Checks/Tests")
    ]
)
