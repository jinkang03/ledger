import SwiftUI
import UniformTypeIdentifiers

public struct RootTabView: View {
    @Environment(AppState.self) private var appState
    private let quickRouter = QuickActionRouter.shared

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        ZStack(alignment: .bottom) {
            TabView(selection: $state.selectedTab) {
                Tab("总览", systemImage: "chart.pie.fill", value: AppTab.home) {
                    HomeView()
                }
                Tab("明细", systemImage: "list.bullet.rectangle.portrait.fill", value: AppTab.ledger) {
                    LedgerListView()
                }
                Tab("资产", systemImage: "creditcard.fill", value: AppTab.assets) {
                    AssetsView()
                }
                Tab("预算", systemImage: "gauge.with.dots.needle.33percent", value: AppTab.budget) {
                    BudgetView()
                }
            }
            .tabBarMinimizeBehavior(.onScrollDown)

            // Floating Liquid Glass Quick-Entry FAB (right-hand thumb zone above tab bar)
            VStack(spacing: 12) {
                if let toast = state.toast {
                    FloatingToastBanner(
                        toast: toast,
                        onUndo: { state.performUndo() },
                        onJump: { y, m in
                            state.selectedYear = y
                            state.selectedMonth = m
                            state.syncPeriodToFilter()
                            state.toast = nil
                        }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.horizontal, 16)
                }

                if !state.isLedgerSelecting {
                    HStack {
                        Spacer()
                        floatingAddButton
                            .padding(.trailing, 18)
                    }
                }
            }
            .padding(.bottom, 64)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: state.toast)

            // Privacy Curtain in App Switcher
            if state.isLockEnabled && state.isSceneInactive && state.isUnlocked {
                privacyCurtain
                    .transition(.opacity)
            }

            // Full Biometric Lock Screen
            if state.isLockEnabled && !state.isUnlocked {
                lockOverlay
                    .transition(.opacity)
            }
        }
        .sheet(item: $state.activeSheet) { sheet in
            switch sheet {
            case .quickEntry(let editing, let initialType):
                QuickEntrySheet(editing: editing, initialType: initialType)
                    .presentationDragIndicator(.visible)
            case .accountEditor(let account):
                AccountEditorSheet(existing: account)
            case .allocationEditor(let allocation, let defaultYear, let defaultMonth):
                AllocationEditorSheet(existing: allocation, defaultYear: defaultYear, defaultMonth: defaultMonth)
            case .goalEditor(let goal):
                GoalEditorSheet(existing: goal)
            case .settings:
                SettingsView()
            case .templatesAndRecurring:
                NavigationStack {
                    TemplatesAndRecurringView()
                }
            case .homeLayout:
                HomeLayoutEditorSheet()
            case .themeStudio:
                NavigationStack {
                    ThemeStudioView(showDoneButton: true)
                }
            }
        }
        .tint(state.themeConfig.style.accentColor)
        .preferredColorScheme(state.themeConfig.appearance.colorScheme)
        .sheet(item: Binding(
            get: { state.activeSheet == nil ? state.pendingImport : nil },
            set: { if $0 == nil { state.pendingImport = nil } }
        )) { pending in
            ImportPreviewSheet(pending: pending)
        }
        .fileImporter(
            isPresented: $state.showFileImporter,
            allowedContentTypes: Self.supportedImportTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    state.handleIncomingFileURL(url)
                }
            case .failure(let error):
                state.showToast("未选择文件：\(error.localizedDescription)", isError: true)
            }
        }
        .onChange(of: quickRouter.pendingRoute) { _, _ in
            drainPendingQuickRoute()
        }
        .onChange(of: state.isLoaded) { _, _ in
            drainPendingQuickRoute()
        }
        .onChange(of: state.isUnlocked) { _, _ in
            drainPendingQuickRoute()
        }
        .onAppear {
            drainPendingQuickRoute()
        }
    }

    private func drainPendingQuickRoute() {
        guard appState.isLoaded, appState.isUnlocked else { return }
        guard let route = quickRouter.consume() else { return }
        Haptics.light()
        switch route {
        case .quickEntry(let txType):
            appState.activeSheet = .quickEntry(editing: nil, initialType: txType)
        case .budget:
            appState.activeSheet = nil
            appState.selectedTab = .budget
        case .reimbursePending:
            appState.activeSheet = nil
            appState.jumpToLedger(type: .reimbursePending, ignorePeriod: true)
        case .assets:
            appState.activeSheet = nil
            appState.selectedTab = .assets
        }
    }

    private var floatingAddButton: some View {
        Button {
            Haptics.medium()
            appState.activeSheet = .quickEntry(editing: nil, initialType: nil)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .bold))
                Text("记一笔")
                    .font(.subheadline.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 50)
        }
        .glassEffect(.regular.tint(.accentColor).interactive(), in: .capsule)
        .shadow(color: Color.accentColor.opacity(0.30), radius: 14, x: 0, y: 6)
        .contextMenu {
            Button {
                appState.activeSheet = .quickEntry(editing: nil, initialType: .expense)
            } label: {
                Label("记一笔支出", systemImage: "minus.circle")
            }
            Button {
                appState.activeSheet = .quickEntry(editing: nil, initialType: .income)
            } label: {
                Label("记一笔收入", systemImage: "plus.circle")
            }
            Button {
                appState.activeSheet = .quickEntry(editing: nil, initialType: .transfer)
            } label: {
                Label("记一笔转账", systemImage: "arrow.left.arrow.right")
            }
            Divider()
            Button {
                appState.activeSheet = .allocationEditor(nil, defaultYear: appState.selectedYear, defaultMonth: appState.selectedMonth)
            } label: {
                Label("记一笔资金分配", systemImage: "arrow.triangle.branch")
            }
        }
        .accessibilityLabel("记一笔")
    }

    private var privacyCurtain: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            VStack(spacing: 10) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.accentColor)
                Text("记账已保护")
                    .font(.headline)
            }
        }
    }

    private var lockOverlay: some View {
        ZStack {
            AmbientBackground()
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color.accentColor.opacity(0.16))
                        .frame(width: 82, height: 82)
                    Image(systemName: "faceid")
                        .font(.system(size: 38, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }

                VStack(spacing: 6) {
                    Text("账本已锁定")
                        .font(.title2.weight(.bold))
                    Text("请验证 \(BiometricLockService.biometryLabel()) 查看个人账本")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Button {
                    Task {
                        let ok = await BiometricLockService.authenticate()
                        if ok {
                            withAnimation(.easeOut(duration: 0.25)) {
                                appState.isUnlocked = true
                            }
                        }
                    }
                } label: {
                    Label("解锁账本", systemImage: "lock.open.fill")
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 24)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
            }
        }
    }

    private static var supportedImportTypes: [UTType] {
        var list: [UTType] = [.json]
        if let xlsx = UTType(filenameExtension: "xlsx") {
            list.append(xlsx)
        }
        return list
    }
}
