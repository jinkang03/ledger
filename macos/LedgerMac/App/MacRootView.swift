import SwiftUI
import UniformTypeIdentifiers

public struct MacRootView: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.colorScheme) private var scheme
    @State private var isDropTargeted = false

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let years = Array(Set(state.desktopSummary.years + [state.selectedYear, state.selectedYear - 1])).sorted(by: >)
        let netWorth = state.desktopSummary.netWorth

        ZStack {
            if state.isLockEnabled && !state.isUnlocked {
                lockedView
            } else if state.loadError != nil {
                RecoveryView()
            } else if !state.isLoaded {
                ProgressView("正在打开账本…")
            } else {
            NavigationSplitView {
                List(selection: $state.selectedSection) {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(state.currentName + " · 净资产").lineLimit(1)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            MoneyText(netWorth, hidden: state.hideAmounts, size: 20, weight: .bold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .padding(.vertical, 6)
                    }

                    Section("账本") {
                        ForEach(MacSection.primaryTabs) { sec in
                            Label(sec.rawValue, systemImage: sec.systemImage)
                                .tag(sec)
                        }
                    }

                    Section("工具与同步") {
                        ForEach(MacSection.toolTabs) { sec in
                            Label(sec.rawValue, systemImage: sec.systemImage)
                                .tag(sec)
                        }
                    }
                }
                .listStyle(.sidebar)
                .navigationSplitViewColumnWidth(min: 196, ideal: 220, max: 260)
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 0) {
                        Divider()
                        HStack {
                            Circle()
                                .fill(state.isDirty ? AppTheme.warningColor : AppTheme.incomeColor)
                                .frame(width: 7, height: 7)
                            Text(state.saveStatusText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text((Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "3.2.4")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    .background(.bar)
                }
            } detail: {
                ZStack(alignment: .bottom) {
                    MacAmbientBackground().allowsHitTesting(false)

                    Group {
                        switch state.selectedSection {
                        case .home:
                            NavigationStack { MacHomeView() }.formStyle(.grouped)
                        case .distribution:
                            NavigationStack { IncomeDistribution() }.formStyle(.grouped)
                        case .planning:
                            MacPlanningView().formStyle(.grouped)
                        case .books:
                            NavigationStack { BookManager() }.formStyle(.grouped)
                        case .ledger:
                            MacLedgerView()
                        case .assets:
                            AssetsView().formStyle(.grouped)
                        case .budget:
                            BudgetView().formStyle(.grouped)
                        case .templates:
                            MacTemplatesView()
                        case .sync:
                            MacSyncHubView()
                        case .backups:
                            MacBackupHistoryView()
                        case .theme:
                            MacThemeStudioView()
                        }
                    }
                    .id(state.bookID)
                    .modifier(StableScrollEdge())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .safeAreaInset(edge: .top) {
                        if case .failed(let reason) = state.saveBannerState {
                            VStack(spacing: 0) {
                                HStack(spacing: 10) {
                                    Label(reason, systemImage: "exclamationmark.triangle.fill")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(AppTheme.warningColor)
                                        .lineLimit(2)
                                    Spacer()
                                    Button("重试保存") { Task { await state.flushPendingSave() } }
                                        .adaptiveSecondaryButtonStyle()
                                        .controlSize(.small)
                                    Button("备份修改并重载") { Task { await state.backupAndReload() } }
                                        .adaptiveSecondaryButtonStyle()
                                        .controlSize(.small)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(AppTheme.warningColor.opacity(0.12))
                                .background(.bar)
                                Divider()
                            }
                        }
                    }

                    if let toast = state.toast {
                        MacToastBanner(
                            toast: toast,
                            onUndo: { state.performUndo() },
                            onJump: { y, m in
                                state.selectedYear = y
                                state.selectedMonth = m
                                state.syncPeriodToFilter()
                                state.toast = nil
                            }
                        )
                        .padding(.bottom, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.32, dampingFraction: 0.85), value: state.toast)
                .toolbarBackground(.hidden, for: .windowToolbar)
                .navigationTitle(state.selectedSection.rawValue)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        if [.home, .ledger, .assets, .budget, .distribution].contains(state.selectedSection) && !(state.selectedSection == .ledger && state.ledgerFilter.ignorePeriod) {
                            MacPeriodPickerBar(state: state, year: state.selectedYear,
                                               month: state.selectedMonth, today: state.today, years: years)
                                .frame(width: 236, height: 32)
                        }
                    }

                    ToolbarItemGroup(placement: .primaryAction) {
                        if state.selectedSection == .home {
                            Button {
                                state.activeSheet = .homeLayout
                            } label: {
                                Image(systemName: "square.grid.2x2")
                            }
                            .help("调整总览板块顺序")
                        }

                        Button {
                            state.hideAmounts.toggle()
                        } label: {
                            Image(systemName: state.hideAmounts ? "eye.slash" : "eye")
                        }
                        .help(state.hideAmounts ? "显示金额" : "隐藏金额")
                    }

                    if #available(macOS 26.0, *) {
                        ToolbarItem(placement: .primaryAction) {
                            MacToolbarQuickEntryButton {
                                state.activeSheet = .quickEntry(editing: nil, initialType: nil)
                            }
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(placement: .primaryAction) {
                            MacToolbarQuickEntryButton {
                                state.activeSheet = .quickEntry(editing: nil, initialType: nil)
                            }
                        }
                    }
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleFileDrop(providers)
            }
            .overlay {
                if isDropTargeted {
                    let accent = state.accentColor(for: scheme)
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(accent, style: StrokeStyle(lineWidth: 2.5, dash: [10, 6]))
                        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "tray.and.arrow.down.fill")
                                    .font(.system(size: 38))
                                    .foregroundStyle(accent)
                                Text("松开即可导入 JSON / Excel 账本")
                                    .font(.headline)
                            }
                            .padding(24)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .padding(16)
                }
            }

            }
        }
        .disabled(state.replacing)
        .onChange(of: state.isUnlocked) { _, unlocked in
            if !unlocked { state.activeSheet = nil; state.pendingImport = nil; state.lanSyncStopNonce += 1 }
        }
        .alert("原账单已恢复到待核对", isPresented: Binding(get:{ state.deletedFixedBillNotice != nil && state.isUnlocked },
            set:{if !$0 { state.deletedFixedBillNotice=nil }}), presenting:state.deletedFixedBillNotice) { notice in
            Button("保留待核对",role:.cancel) {}
            Button("跳过本期") {
                if let rule=state.document.recurringRules.first(where:{$0.id==notice.ruleId}) {
                    state.skipRecurringRule(rule,forMonth:notice.month)
                }
            }
        } message: { Text($0.month + " · " + $0.ruleTitle) }
        .sheet(item: $state.activeSheet) { sheet in
            switch sheet {
            case .quickEntry(let editing, let initialType):
                QuickEntrySheet(editing: editing, initialType: initialType)
                    .background(Color(nsColor: .windowBackgroundColor)).presentationSizing(.fitted)
            case .accountEditor(let acc):
                AccountEditorSheet(existing: acc).macPanel()
            case .allocationEditor(let al, let defaultYear, let defaultMonth):
                AllocationEditorSheet(existing: al, defaultYear: defaultYear, defaultMonth: defaultMonth).macPanel()
            case .goalEditor(let g):
                GoalEditorSheet(existing: g).macPanel()
            case .incomePlans:
                ZStack {
                    MacAmbientBackground().allowsHitTesting(false)
                    NavigationStack {
                        IncomeDistribution()
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("关闭") { state.activeSheet = nil }
                                }
                            }
                    }
                }
                .formStyle(.grouped)
                .frame(width: 820, height: 580)
            case .settings:
                VStack(spacing: 0) {
                    MacSettingsView()
                    sheetFooter(title: "完成", primary: true) { state.activeSheet = nil }
                }
                .formStyle(.grouped)
                .frame(width: 660, height: 690)
            case .templatesAndRecurring:
                VStack(spacing: 0) {
                    ZStack {
                        MacAmbientBackground().allowsHitTesting(false)
                        MacTemplatesView()
                    }
                    sheetFooter(title: "关闭", primary: false) { state.activeSheet = nil }
                }
                .formStyle(.grouped)
                .frame(width: 800, height: 580)
            case .themeStudio:
                VStack(spacing: 0) {
                    ZStack {
                        MacAmbientBackground().allowsHitTesting(false)
                        MacThemeStudioView()
                    }
                    sheetFooter(title: "完成", primary: true) { state.activeSheet = nil }
                }
                .formStyle(.grouped)
                .frame(width: 820, height: 600)
            case .homeLayout:
                MacHomeLayoutSheet().formStyle(.grouped)
            }
        }
        .tint(state.accentColor(for: scheme))
        .preferredColorScheme(state.themeConfig.appearance.colorScheme)
        .sheet(item: $state.pendingImport) { pending in
            ImportPreviewSheet(pending: pending).macPanel()
        }
    }

    @ViewBuilder
    private func sheetFooter(title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Spacer()
                if primary {
                    Button(title, action: action)
                        .adaptivePrimaryButtonStyle()
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(title, action: action)
                        .adaptiveSecondaryButtonStyle()
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(.bar)
    }

    private var lockedView: some View {
        let accent = appState.accentColor(for: scheme)
        return ZStack {
            MacAmbientBackground()
            Rectangle().fill(.ultraThinMaterial)
            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(accent)
                Text("账本已锁定").font(.title2.weight(.bold))
                Text("请验证 \(BiometricLockService.biometryLabel()) 以解锁查看")
                    .font(.subheadline).foregroundStyle(.secondary)
                if !BiometricLockService.available {
                    Text("暂时无法验证身份，请检查系统登录密码后重试。").foregroundStyle(.secondary)
                }
                Button("解锁账本") {
                    Task {
                        if await BiometricLockService.authenticate() {
                            appState.isUnlocked = true
                        }
                    }
                }
                .adaptivePrimaryButtonStyle()
            }
        }
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        let state = appState
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let direct = item as? URL {
                url = direct
            } else {
                url = nil
            }
            guard let fileURL = url else { return }
            let ext = fileURL.pathExtension.lowercased()
            guard ext == "json" || ext == "xlsx" else { return }
            Task { @MainActor in
                state.handleIncomingFileURL(fileURL)
            }
        }
        return true
    }
}

/// Keep the same backdrop beneath the title bar as the active scroll view changes.
private struct StableScrollEdge: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}

/// Crisp, single-layer toolbar primary button with clean Capsule edges on macOS 15 and macOS 26.
private struct MacToolbarQuickEntryButton: View {
    @Environment(MacAppState.self) private var state
    @Environment(\.colorScheme) private var scheme
    @State private var isHovered = false
    let action: () -> Void

    var body: some View {
        let accent = state.accentColor(for: scheme)
        let fg = state.onAccentForeground(for: scheme)
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "plus")
                    .font(.system(size: 11.5, weight: .bold))
                Text("记一笔")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                shape
                    .fill(accent)
                    .overlay {
                        shape
                            .fill(isHovered ? Color.white.opacity(scheme == .dark ? 0.14 : 0.10) : Color.clear)
                    }
                    .overlay {
                        shape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(scheme == .dark ? 0.24 : 0.30), Color.black.opacity(0.10)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.75
                            )
                    }
            }
            .shadow(color: accent.opacity(scheme == .dark ? 0.20 : 0.14), radius: isHovered ? 4 : 2, x: 0, y: 1)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .help("记一笔 (⌘N)")
        .accessibilityLabel("记一笔")
    }
}
