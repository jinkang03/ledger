import SwiftUI
import UniformTypeIdentifiers

public struct MacRootView: View {
    @Environment(MacAppState.self) private var appState
    @State private var isDropTargeted = false

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let years = Array(Set(LedgerCalculator.availableYears(in: state.document) + [state.selectedYear, state.selectedYear - 1])).sorted(by: >)
        let netWorth = LedgerCalculator.netWorth(in: state.document)

        ZStack {
            NavigationSplitView {
                List(selection: $state.selectedSection) {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("总净资产")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            MoneyText(netWorth, hidden: state.hideAmounts, size: 20, weight: .bold)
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
                    HStack {
                        Circle()
                            .fill(AppTheme.incomeColor)
                            .frame(width: 7, height: 7)
                        Text(state.saveStatusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("schema 1")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            } detail: {
                ZStack(alignment: .bottom) {
                    MacAmbientBackground()

                    Group {
                        switch state.selectedSection {
                        case .home:
                            MacHomeView()
                        case .ledger:
                            MacLedgerView()
                        case .assets:
                            MacAssetsView()
                        case .budget:
                            MacBudgetView()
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
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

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
                .navigationTitle(state.selectedSection.rawValue)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        if [.home, .ledger, .assets, .budget].contains(state.selectedSection) {
                            MacPeriodPickerBar(
                                year: $state.selectedYear,
                                month: $state.selectedMonth,
                                availableYears: years
                            )
                            .onChange(of: state.selectedYear) { _, _ in state.syncPeriodToFilter() }
                            .onChange(of: state.selectedMonth) { _, _ in state.syncPeriodToFilter() }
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

                        Button {
                            state.activeSheet = .quickEntry(editing: nil, initialType: nil)
                        } label: {
                            Label("记一笔", systemImage: "plus")
                        }
                        .adaptivePrimaryButtonStyle()
                        .help("记一笔 (⌘N)")
                    }
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleFileDrop(providers)
            }
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                        .background(Color.accentColor.opacity(0.08))
                        .overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "tray.and.arrow.down.fill")
                                    .font(.system(size: 40))
                                    .foregroundStyle(Color.accentColor)
                                Text("松开即可导入 JSON / Excel 账本")
                                    .font(.headline)
                            }
                            .padding(24)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .padding(16)
                }
            }

            if state.isLockEnabled && !state.isUnlocked {
                ZStack {
                    MacAmbientBackground()
                    Rectangle().fill(.ultraThinMaterial)
                    VStack(spacing: 18) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(Color.accentColor)
                        Text("账本已锁定").font(.title2.weight(.bold))
                        Text("请验证 \(BiometricLockService.biometryLabel()) 以解锁查看")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("解锁账本") {
                            Task {
                                if await BiometricLockService.authenticate() {
                                    state.isUnlocked = true
                                }
                            }
                        }
                        .adaptivePrimaryButtonStyle()
                    }
                }
            }
        }
        .sheet(item: $state.activeSheet) { sheet in
            switch sheet {
            case .quickEntry(let editing, let initialType):
                MacQuickEntrySheet(editing: editing, initialType: initialType)
            case .accountEditor(let acc):
                MacAccountEditorSheet(existing: acc)
            case .allocationEditor(let al, let defaultYear, let defaultMonth):
                MacAllocationEditorSheet(existing: al, defaultYear: defaultYear, defaultMonth: defaultMonth)
            case .goalEditor(let g):
                MacGoalEditorSheet(existing: g)
            case .homeLayout:
                MacHomeLayoutSheet()
            }
        }
        .tint(state.themeConfig.style.accentColor)
        .preferredColorScheme(state.themeConfig.appearance.colorScheme)
        .sheet(item: $state.pendingImport) { pending in
            MacImportPreviewSheet(pending: pending)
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
