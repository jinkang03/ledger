import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
private final class PrivacyShieldWindowController {
    static let shared = PrivacyShieldWindowController()
    private var shieldWindow: UIWindow?

    @discardableResult
    func setVisible(_ visible: Bool, accent: Color, colorScheme: ColorScheme?) -> Bool {
        if visible {
            if shieldWindow != nil { return true }
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let activeScene = scenes.first { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive } ?? scenes.first
            guard let scene = activeScene else { return false }
            let win = UIWindow(windowScene: scene)
            win.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
            win.backgroundColor = UIColor.clear
            let root = ZStack {
                Color(uiColor: .systemBackground).opacity(0.76)
                    .ignoresSafeArea()
                Rectangle()
                    .fill(.thickMaterial)
                    .ignoresSafeArea()
                VStack(spacing: 10) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(accent)
                    Text("记账已保护")
                        .font(.headline)
                }
            }
            .preferredColorScheme(colorScheme)
            let host = UIHostingController(rootView: root)
            host.view.backgroundColor = UIColor.clear
            win.rootViewController = host
            win.isHidden = false
            shieldWindow = win
            return true
        } else {
            shieldWindow?.isHidden = true
            shieldWindow?.rootViewController = nil
            shieldWindow = nil
            return false
        }
    }
}

public struct RootTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme
    @State private var hasExternalShieldWindow = false
    private let quickRouter = QuickActionRouter.shared

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        ZStack(alignment: .bottom) {
            if state.isLoaded && state.isUnlocked {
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
            .id(state.bookID)

            // Only transient notifications overlay content. Entry actions live in the page headers.
            VStack(spacing: 10) {
                if case .failed(let msg) = state.saveBannerState {
                    let bannerFg = AppTheme.onSemanticFillForeground(for: scheme)
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(bannerFg)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("保存未落盘")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(bannerFg)
                            Text(msg)
                                .font(.caption2)
                                .foregroundStyle(bannerFg.opacity(0.92))
                                .lineLimit(2)
                        }
                        Spacer()
                        Button {
                            Haptics.light()
                            Task { await state.flushPendingSave() }
                        } label: {
                            Text("重试")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(bannerFg.opacity(0.18), in: Capsule())
                                .foregroundStyle(bannerFg)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(AppTheme.expenseColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 16)
                }

                if state.activeSheet == nil, state.pendingImport == nil, let toast = state.toast {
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

            }
            .padding(.bottom, 76)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: state.toast)

            } else if state.isUnlocked {
                if state.loadError != nil { RecoveryView() } else { ProgressView().frame(maxHeight:.infinity) }
            }

            // Fallback Privacy Curtain only when external alert-level shield window is unavailable
            if state.isLockEnabled && state.isSceneInactive && state.isUnlocked && !hasExternalShieldWindow {
                privacyCurtain
                    .transition(.opacity)
            }

            // Full Biometric Lock Screen
            if state.isLockEnabled && !state.isUnlocked {
                lockOverlay
                    .transition(.opacity)
            }
        }
        .disabled(state.replacing)
        .sheet(item: $state.activeSheet) { sheet in
            switch sheet {
            case .quickEntry(let editing, let initialType):
                QuickEntrySheet(editing: editing, initialType: initialType)
                    .presentationDragIndicator(.visible)
            case .incomePlans:
                NavigationStack {
                    IncomeDistribution()
                        .toolbar { ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") { state.activeSheet = nil }
                        } }
                }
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
                    TemplatesAndRecurringView(showDoneButton: true)
                }
            case .homeLayout:
                HomeLayoutEditorSheet()
            case .themeStudio:
                NavigationStack {
                    ThemeStudioView(showDoneButton: true)
                }
            }
        }
        .tint(state.themeConfig.style.tint(for: state.themeConfig.appearance.colorScheme ?? scheme))
        .preferredColorScheme(state.themeConfig.appearance.colorScheme)
        .sheet(item: Binding(
            get: { state.isUnlocked && state.isLoaded && state.activeSheet == nil ? state.pendingImport : nil },
            set: { if $0 == nil { state.pendingImport = nil } }
        )) { pending in
            ImportPreviewSheet(pending: pending)
        }
        .alert(
            state.deletedFixedBillNotice?.isDeleted == false ? "固定账单预留已恢复" : "已删除固定账单实记，预留已自动恢复",
            isPresented: Binding(
                get: { state.deletedFixedBillNotice != nil },
                set: { if !$0 { state.deletedFixedBillNotice = nil } }
            ),
            presenting: state.deletedFixedBillNotice
        ) { notice in
            Button("保持为待办预留（推荐）", role: .cancel) {
                state.deletedFixedBillNotice = nil
            }
            Button("本期改为跳过") {
                if let rule = state.document.recurringRules.first(where: { $0.id == notice.ruleId }) {
                    state.skipRecurringRule(rule, forMonth: notice.month)
                }
                state.deletedFixedBillNotice = nil
            }
        } message: { notice in
            Text("「\(notice.ruleTitle)」(\(notice.month)) 已重新回到待核对清单并恢复资金预留。若本期实际无需扣款，可改为跳过。")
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
            updatePrivacyShieldWindow()
        }
        .onChange(of: state.isSceneInactive) { _, _ in
            updatePrivacyShieldWindow()
        }
        .onChange(of: state.isLockEnabled) { _, _ in
            updatePrivacyShieldWindow()
        }
        .onAppear {
            drainPendingQuickRoute()
            updatePrivacyShieldWindow()
        }
    }

    private func updatePrivacyShieldWindow() {
        let show = appState.isLockEnabled && appState.isSceneInactive && appState.isUnlocked
        hasExternalShieldWindow = PrivacyShieldWindowController.shared.setVisible(
            show,
            accent: appState.accentColor(for: scheme),
            colorScheme: appState.themeConfig.appearance.colorScheme
        )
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

    private var privacyCurtain: some View {
        ZStack {
            Color(uiColor: .systemBackground).opacity(0.76)
                .ignoresSafeArea()
            Rectangle()
                .fill(.thickMaterial)
                .ignoresSafeArea()
            VStack(spacing: 10) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(appState.accentColor(for: scheme))
                Text("记账已保护")
                    .font(.headline)
            }
        }
    }

    private var lockOverlay: some View {
        let accent = appState.accentColor(for: scheme)
        return ZStack {
            AmbientBackground()
            Rectangle()
                .fill(.thickMaterial)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(accent.opacity(0.16))
                        .frame(width: 82, height: 82)
                    Image(systemName: BiometricLockService.biometrySymbol())
                        .font(.system(size: 38, weight: .medium))
                        .foregroundStyle(accent)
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
                        .foregroundStyle(appState.onAccentForeground(for: scheme))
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

struct QuickEntryButton: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme
    var inToolbar = false
    var iconOnly = false

    var body: some View {
        let accent = appState.accentColor(for: scheme)
        Button {
            Haptics.medium()
            appState.activeSheet = .quickEntry(editing: nil, initialType: nil)
        } label: {
            if iconOnly {
                Image(systemName: inToolbar ? "square.and.pencil" : "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(appState.onAccentForeground(for: scheme))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            } else {
                HStack(spacing: 6) {
                    Image(systemName: inToolbar ? "square.and.pencil" : "plus")
                        .font(.system(size: 15, weight: .bold))
                    Text("记一笔")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundStyle(appState.onAccentForeground(for: scheme))
                .padding(.horizontal, 14)
                .frame(minWidth: 44, minHeight: 44)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .contentShape(Capsule())
            }
        }
        .modifier(QuickEntryGlassModifier(iconOnly: iconOnly, accent: accent))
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
                appState.activeSheet = .incomePlans
            } label: {
                Label("分配到账收入", systemImage: "arrow.triangle.branch")
            }
        }
        .accessibilityLabel("记一笔")
    }

}

private struct QuickEntryGlassModifier: ViewModifier {
    let iconOnly: Bool
    let accent: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        if iconOnly {
            content.glassEffect(.regular.tint(accent).interactive(), in: .circle)
        } else {
            content.glassEffect(.regular.tint(accent).interactive(), in: .capsule)
        }
    }
}
