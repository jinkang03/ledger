import AppKit
import SwiftUI

@MainActor
final class LedgerMacDelegate: NSObject, NSApplicationDelegate {
    weak var state: AppState?
    private var ending = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let state, state.isSaving else { return .terminateNow }
        guard !ending else { return .terminateLater }
        ending = true
        Task { @MainActor in
            while state.replacing { try? await Task.sleep(for: .milliseconds(30)) }
            await state.flushPendingSave()
            let saved = !state.isSaving
            ending = false
            sender.reply(toApplicationShouldTerminate: saved)
            if !saved {
                sender.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
                let alert = NSAlert()
                alert.messageText = "账本没有保存，已取消退出"
                alert.informativeText = "请检查磁盘空间与写入权限，返回账本重试保存。"
                alert.runModal()
            }
        }
        return .terminateLater
    }
}

@main
struct LedgerMacApp: App {
    @NSApplicationDelegateAdaptor(LedgerMacDelegate.self) private var appDelegate
    @State private var appState = MacAppState()
    @State private var deferredFile: URL?
    private var busy: Bool { !appState.canUseBook || appState.activeSheet != nil || appState.pendingImport != nil }

    var body: some Scene {
        Window("记账", id: "ledger-main") {
            MacRootView()
                .environment(appState)
                .frame(minWidth: 960, minHeight: 640)
                .task {
                    appDelegate.state = appState
                    if !appState.isLoaded { await appState.loadInitialData() }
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
                    if appState.canUseBook { appState.handleIncomingFileURL(url) }
                    else { deferredFile = url }
                }
                .onChange(of: appState.canUseBook) { _, ready in
                    if ready, let url = deferredFile {
                        deferredFile = nil
                        appState.handleIncomingFileURL(url)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    if appState.canUseBook { Task { await appState.reloadIfExternallyModified() } }
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                    appState.handleSystemDayChange()
                }
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("记一笔…") {
                    appState.activeSheet = .quickEntry(editing: nil, initialType: nil)
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(busy)

                Button("新账户…") {
                    appState.activeSheet = .accountEditor(nil)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(busy)

                Divider()

                Button("从文件导入 JSON / Excel…") {
                    appState.presentImportPanel()
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(busy)

                Button("导出 Excel 明细…") {
                    appState.exportXLSXWithPanel()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(busy)

                Button("导出 ledger.json 备份…") {
                    appState.exportJSONWithPanel()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(busy)
            }

            CommandGroup(replacing: .undoRedo) {
                Button("撤销上次删除") {
                    appState.performUndo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(busy || !appState.canUndo)
            }

            CommandMenu("视图") {
                Button("总览") { appState.selectedSection = .home }
                    .keyboardShortcut("1", modifiers: .command)
                    .disabled(busy)
                Button("明细") { appState.selectedSection = .ledger }
                    .keyboardShortcut("2", modifiers: .command)
                    .disabled(busy)
                Button("资产") { appState.selectedSection = .assets }
                    .keyboardShortcut("3", modifiers: .command)
                    .disabled(busy)
                Button("预算") { appState.selectedSection = .budget }
                    .keyboardShortcut("4", modifiers: .command)
                    .disabled(busy)

                Divider()

                Button("搜索明细") {
                    appState.selectedSection = .ledger
                    appState.focusSearchTrigger += 1
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(busy)

                Button("上一周期") { appState.stepPeriod(by: -1) }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(busy)
                Button("下一周期") { appState.stepPeriod(by: 1) }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(busy)

                Divider()

                Button(appState.hideAmounts ? "显示金额" : "隐藏金额") {
                    appState.hideAmounts.toggle()
                }
                .keyboardShortcut("h", modifiers: [.command, .option])
                .disabled(busy)

                Button("立即锁定账本") {
                    appState.isLockEnabled = true
                    appState.isUnlocked = false
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(!appState.canUseBook || !BiometricLockService.available)
            }
        }

        Settings {
            if appState.canUseBook {
                MacSettingsView().environment(appState)
            } else {
                Text("请先在主窗口打开并解锁账本").padding(40)
            }
        }
    }
}
