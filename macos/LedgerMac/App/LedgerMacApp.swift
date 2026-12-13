import AppKit
import SwiftUI

final class LedgerMacDelegate: NSObject, NSApplicationDelegate {
    var onWillTerminate: (() -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        onWillTerminate?()
    }
}

@main
struct LedgerMacApp: App {
    @NSApplicationDelegateAdaptor(LedgerMacDelegate.self) private var appDelegate
    @State private var appState = MacAppState()

    var body: some Scene {
        WindowGroup("记账") {
            MacRootView()
                .environment(appState)
                .frame(minWidth: 960, minHeight: 640)
                .task {
                    let state = appState
                    appDelegate.onWillTerminate = {
                        Task { @MainActor in
                            await state.flushPendingSave()
                        }
                    }
                    await appState.loadInitialData()
                    if appState.isLockEnabled && !appState.isUnlocked {
                        if await BiometricLockService.authenticate() {
                            appState.isUnlocked = true
                        }
                    }
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
                    if appState.isLockEnabled { appState.isUnlocked = false }
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
                    if appState.isLockEnabled { appState.isUnlocked = false }
                }
                .onOpenURL { url in
                    appState.handleIncomingFileURL(url)
                }
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("记一笔…") {
                    appState.activeSheet = .quickEntry(editing: nil, initialType: nil)
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("新账户…") {
                    appState.activeSheet = .accountEditor(nil)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("从文件导入 JSON / Excel…") {
                    appState.presentImportPanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("导出无损 Excel…") {
                    appState.exportXLSXWithPanel()
                }
                .keyboardShortcut("e", modifiers: .command)

                Button("导出 ledger.json 备份…") {
                    appState.exportJSONWithPanel()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .undoRedo) {
                Button("撤销上次删除") {
                    appState.performUndo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!appState.canUndo)
            }

            CommandMenu("视图") {
                Button("总览") { appState.selectedSection = .home }
                    .keyboardShortcut("1", modifiers: .command)
                Button("明细") { appState.selectedSection = .ledger }
                    .keyboardShortcut("2", modifiers: .command)
                Button("资产") { appState.selectedSection = .assets }
                    .keyboardShortcut("3", modifiers: .command)
                Button("预算") { appState.selectedSection = .budget }
                    .keyboardShortcut("4", modifiers: .command)

                Divider()

                Button("搜索明细") {
                    appState.selectedSection = .ledger
                    appState.focusSearchTrigger += 1
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("上一周期") { appState.stepPeriod(by: -1) }
                    .keyboardShortcut("[", modifiers: .command)
                Button("下一周期") { appState.stepPeriod(by: 1) }
                    .keyboardShortcut("]", modifiers: .command)

                Divider()

                Button(appState.hideAmounts ? "显示金额" : "隐藏金额") {
                    appState.hideAmounts.toggle()
                }
                .keyboardShortcut("h", modifiers: [.command, .option])

                Button("立即锁定账本") {
                    appState.isLockEnabled = true
                    appState.isUnlocked = false
                }
                .keyboardShortcut("l", modifiers: .command)
            }
        }

        Settings {
            MacSettingsView()
                .environment(appState)
        }
    }
}
