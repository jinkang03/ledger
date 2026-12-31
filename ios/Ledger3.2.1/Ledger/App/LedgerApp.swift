import SwiftUI
import UIKit

@MainActor
final class LedgerSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem {
            QuickActionRouter.shared.handleShortcutType(item.type)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        let handled = QuickActionRouter.shared.handleShortcutType(shortcutItem.type)
        completionHandler(handled)
    }
}

@MainActor
final class LedgerAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let item = options.shortcutItem {
            QuickActionRouter.shared.handleShortcutType(item.type)
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = LedgerSceneDelegate.self
        return config
    }
}

@MainActor
private final class BackgroundSaveGuard {
    private var id: UIBackgroundTaskIdentifier = .invalid

    func begin() {
        id = UIApplication.shared.beginBackgroundTask(withName: "LedgerFlushSave") { [weak self] in
            Task { @MainActor in self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        let current = id
        id = .invalid
        UIApplication.shared.endBackgroundTask(current)
    }
}

@main
struct LedgerApp: App {
    @UIApplicationDelegateAdaptor(LedgerAppDelegate.self) private var appDelegate
    @State private var appState: AppState
    @State private var isAuthenticating = false
    @State private var suppressAutoAuth = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        if let idx = ProcessInfo.processInfo.arguments.firstIndex(of: "--qa-scenario"),
           ProcessInfo.processInfo.arguments.indices.contains(idx + 1) {
            let scenario = ProcessInfo.processInfo.arguments[idx + 1]
            let qaDir = FileManager.default.temporaryDirectory.appendingPathComponent("ledger-qa-scenario-\(scenario)", isDirectory: true)
            try? FileManager.default.removeItem(at: qaDir)
            try? FileManager.default.createDirectory(at: qaDir, withIntermediateDirectories: true)
            let store = LedgerStore(baseDirectory: qaDir)
            let st = AppState(store: store)
            if ProcessInfo.processInfo.arguments.contains("--qa-dark") {
                st.themeConfig.appearance = .dark
            } else if ProcessInfo.processInfo.arguments.contains("--qa-light") {
                st.themeConfig.appearance = .light
            }
            st.hideAmounts = ProcessInfo.processInfo.arguments.contains("--qa-hide")
            _appState = State(initialValue: st)
            return
        }
        #endif
        _appState = State(initialValue: AppState())
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(appState)
                .task {
                    PhoneBridge.shared.activate()
                    await appState.loadInitialData()
                    #if DEBUG
                    if let idx = ProcessInfo.processInfo.arguments.firstIndex(of: "--qa-scenario"),
                       ProcessInfo.processInfo.arguments.indices.contains(idx + 1) {
                        seedQAScenario(ProcessInfo.processInfo.arguments[idx + 1])
                    }
                    #endif
                    await requestBiometricUnlockIfNeeded()
                }
                .onOpenURL { url in
                    if !QuickActionRouter.shared.handleURL(url) {
                        appState.handleIncomingFileURL(url)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification).receive(on: RunLoop.main)) { _ in
                    appState.handleSystemDayChange()
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
                    appState.handleSystemDayChange()
                }
                .onChange(of: scenePhase) { oldPhase, newPhase in
                    switch newPhase {
                    case .active:
                        appState.isSceneInactive = false
                        Task {
                            if appState.isLoaded {
                                await appState.reloadIfExternallyModified()
                            }
                            if oldPhase == .background {
                                suppressAutoAuth = false
                                await requestBiometricUnlockIfNeeded()
                            }
                        }
                    case .inactive:
                        appState.isSceneInactive = true
                        Task {
                            await appState.flushPendingSave()
                        }
                    case .background:
                        appState.isSceneInactive = true
                        suppressAutoAuth = false
                        if appState.isLockEnabled {
                            appState.isUnlocked = false
                            appState.activeSheet = nil
                            appState.pendingImport = nil
                            appState.calendarDate = nil
                        }
                        let bg = BackgroundSaveGuard()
                        bg.begin()
                        Task {
                            defer { bg.end() }
                            await appState.flushPendingSave()
                        }
                    @unknown default:
                        break
                    }
                }
        }
    }

    @MainActor
    private func requestBiometricUnlockIfNeeded() async {
        guard appState.isLockEnabled, !appState.isUnlocked, !isAuthenticating, !suppressAutoAuth else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let ok = await BiometricLockService.authenticate()
        if ok {
            suppressAutoAuth = false
            withAnimation(.easeOut(duration: 0.2)) {
                appState.isUnlocked = true
            }
        } else {
            suppressAutoAuth = true
        }
    }

    #if DEBUG
    @MainActor
    private func seedQAScenario(_ scenario: String) {
        let isScenario2 = scenario == "2"
        appState.isClockPinned = true
        appState.today = isScenario2 ? "2027-01-01" : "2026-12-15"
        appState.selectedYear = isScenario2 ? 2027 : 2026
        appState.selectedMonth = isScenario2 ? 1 : 12
        appState.syncPeriodToFilter()

        var doc = LedgerDocument.empty()
        doc.accounts = [
            Account(id: "salary", name: "工资卡", bank: "招商银行", tail: "4321", tint: "#007aff", initialBalance: isScenario2 ? 2450 : 590),
            Account(id: "saving", name: "储蓄卡", bank: "工商银行", tail: "8899", tint: "#3b82f6", initialBalance: isScenario2 ? 2000 : 0)
        ]
        doc.plan.accounts = ["salary"]
        doc.plan.useCustomAccounts = true
        doc.plan.livingBudget = 150000
        doc.settings.monthlyTotalBudget = 1500
        doc.recurringRules = [
            RecurringRule(id: "loan-bill", title: "月供", dayOfMonth: 20, type: .expense, category: "住房", accountId: "salary", amount: 1800, note: "房贷月供", createdMonth: "2026-12")
        ]
        if !isScenario2 {
            doc.transactions = [
                Transaction(id: "qa-sal", date: "2026-12-15", type: .income, category: "工资", accountId: "salary", amount: 4500, note: "工资到账", createdAt: 1001),
                Transaction(id: "qa-trf", date: "2026-12-15", type: .transfer, category: "储蓄划转", accountId: "salary", toAccountId: "saving", amount: 2000, note: "转入储蓄卡", createdAt: 1002),
                Transaction(id: "qa-metro", date: "2026-12-15", type: .expense, category: "交通", accountId: "salary", amount: 32, note: "地铁充值", createdAt: 1003),
                Transaction(id: "qa-lunch", date: "2026-12-15", type: .expense, category: "餐饮", accountId: "salary", amount: 18, note: "午餐", createdAt: 1004),
                Transaction(id: "qa-daily", date: "2026-12-12", type: .expense, category: "购物", accountId: "salary", amount: 270, note: "日用品", createdAt: 990),
                Transaction(id: "qa-gas", date: "2026-12-08", type: .expense, category: "交通", accountId: "salary", amount: 320, note: "加油", createdAt: 980)
            ]
        }
        if scenario == "empty" {
            doc = .empty()
        }
        if scenario == "charts" {
            appState.homeModuleOrder = [.trendChart, .netWorth, .breakdown, .heroBalance, .budgetAlert, .agenda, .recentTx, .pace, .bigExpenses, .reimbursements]
            appState.hiddenHomeModules = []
            doc.accounts = [
                Account(id: "salary", name: "招商银行工资结算主卡", bank: "招商银行", tail: "4321", tint: "#007aff", initialBalance: 12500),
                Account(id: "saving", name: "工商银行定存储蓄卡", bank: "工商银行", tail: "8899", tint: "#3b82f6", initialBalance: 150000),
                Account(id: "credit", name: "建设银行日常消费白金信用卡", bank: "建设银行", tail: "6608", tint: "#5e5ce6", initialBalance: -2445.84, kind: .credit, creditLimit: 50000, statementDay: 5, dueDay: 25)
            ]
            doc.expenseCategories = [
                ExpenseCategory(name: "汽车", budget: 3000),
                ExpenseCategory(name: "生活", budget: 2500),
                ExpenseCategory(name: "餐饮", budget: 1800),
                ExpenseCategory(name: "交通", budget: 800),
                ExpenseCategory(name: "购物", budget: 1200)
            ]
            let monthlyInc: [Double] = [6200, 4900, 4700, 9100, 5400, 7800, 8100, 8400, 4800, 11200, 7200, 6100]
            let monthlyExp: [Double] = [6100, 4850, 4600, 9050, 6300, 6750, 6500, 4400, 7900, 10200, 10500, 8248.24]
            var rows: [Transaction] = []
            for m in 1...12 {
                let ym = String(format: "2026-%02d", m)
                rows.append(Transaction(id: "ch-inc-\(m)", date: "\(ym)-10", type: .income, category: "工资", accountId: "salary", amount: monthlyInc[m - 1]))
                if m < 12 {
                    rows.append(Transaction(id: "ch-exp-\(m)", date: "\(ym)-12", type: .expense, category: "生活", accountId: "salary", amount: monthlyExp[m - 1]))
                } else {
                    rows.append(Transaction(id: "ch-exp-car", date: "2026-12-05", type: .expense, category: "汽车", accountId: "salary", amount: 3217))
                    rows.append(Transaction(id: "ch-exp-life", date: "2026-12-08", type: .expense, category: "生活", accountId: "salary", amount: 1939.46))
                    rows.append(Transaction(id: "ch-exp-food", date: "2026-12-10", type: .expense, category: "餐饮", accountId: "salary", amount: 1580.78))
                    rows.append(Transaction(id: "ch-exp-shop", date: "2026-12-12", type: .expense, category: "购物", accountId: "credit", amount: 1511))
                }
            }
            doc.transactions = rows
        }
        func makeLoanPayment(id: String, date: String, category: String, amount: Double, note: String, key: String) -> Transaction {
            var tx = Transaction(id: id, date: date, type: .expense, category: category, accountId: "salary", amount: amount, note: note)
            tx.paymentKey = key
            return tx
        }
        if scenario == "3" || scenario == "manual" {
            appState.homeModuleOrder = HomeModuleID.defaultOrder
            appState.hiddenHomeModules = []
            doc.transactions.append(Transaction(id: "qa-trip", date: "2026-12-14", type: .expense,
                                                category: "交通", accountId: "salary", amount: 300,
                                                note: "出差", reimburseStatus: .pending, reimbursedAmount: 100))
            doc.transactions.append(Transaction(id: "qa-part", date: "2026-12-15", type: .income,
                                                category: "报销入账", accountId: "salary", amount: 100,
                                                refundForTxId: "qa-trip", offsetExpenseCategory: "交通"))
            doc.transactions.append(Transaction(id: "qa-future", date: "2026-12-27", type: .expense,
                                                category: "购物", accountId: "salary", amount: 900))
            doc.plan.loans = [
                Loan(id: "qa-car-loan", name: "车贷", principal: 6621606, installment: 148000, apr: 450, term: 49, start: "2026-10", day: 20, account: "salary"),
                Loan(id: "qa-device-loan", name: "数码消费分期", principal: 600000, installment: 50000, apr: 0, term: 12, start: "2026-09", day: 18, account: "salary")
            ]
            doc.transactions.append(contentsOf: [
                makeLoanPayment(id: "qa-car-p0", date: "2026-10-20", category: "车贷", amount: 1480, note: "车贷第1期", key: "qa-car-loan-0"),
                makeLoanPayment(id: "qa-car-p1", date: "2026-11-20", category: "车贷", amount: 1480, note: "车贷第2期", key: "qa-car-loan-1"),
                makeLoanPayment(id: "qa-dev-p0", date: "2026-09-18", category: "购物", amount: 500, note: "数码分期第1期", key: "qa-device-loan-0"),
                makeLoanPayment(id: "qa-dev-p1", date: "2026-10-18", category: "购物", amount: 500, note: "数码分期第2期", key: "qa-device-loan-1"),
                makeLoanPayment(id: "qa-dev-p2", date: "2026-11-18", category: "购物", amount: 500, note: "数码分期第3期", key: "qa-device-loan-2")
            ])
        }
        if scenario == "manual" {
            doc.accounts.append(Account(id: "credit", name: "常用信用卡", bank: "建设银行", tail: "6608", tint: "#5e5ce6", initialBalance: -680, kind: .credit, creditLimit: 20000, statementDay: 5, dueDay: 25))
            doc.expenseCategories = [
                ExpenseCategory(name: "餐饮", budget: 600),
                ExpenseCategory(name: "交通", budget: 500),
                ExpenseCategory(name: "购物", budget: 400),
                ExpenseCategory(name: "住房", budget: 1800),
                ExpenseCategory(name: "日常", budget: 300)
            ]
            doc.transactions.append(Transaction(id: "qa-cc", date: "2026-12-10", type: .expense, category: "餐饮", accountId: "credit", amount: 268, note: "周末聚餐", createdAt: 970))
            doc.transactions.append(Transaction(id: "qa-plan", date: "2026-12-28", type: .income, category: "绩效", accountId: "salary", amount: 1500, note: "预计绩效", createdAt: 960, isPendingPlanned: true))
            doc.templates = [
                TransactionTemplate(id: "tpl-coffee", title: "早餐咖啡", type: .expense, category: "餐饮", accountId: "salary", amount: 18, note: "美式"),
                TransactionTemplate(id: "tpl-metro", title: "地铁通勤", type: .expense, category: "交通", accountId: "salary", amount: 8, note: "地铁")
            ]
            doc.goals = [
                SavingsGoal(id: "g-demo", name: "年度应急储蓄", target: 10000, due: "2027-06-30", accountId: "saving")
            ]
            doc.allocations = [
                Allocation(id: "al-demo", date: "2026-12-15", source: "工资", fromAccountId: "salary", toAccountId: "saving", amount: 2000, note: "月度定存")
            ]
        }
        if ["flow", "five", "loans"].contains(scenario) {
            let income = Transaction(id: "qa-income", date: appState.today, type: .income, category: "工资", accountId: "salary", amount: 10000, note: "12月实发")
            let bonus = Transaction(id: "qa-bonus", date: "2026-12-08", type: .income, category: "绩效", accountId: "salary", amount: 3200, note: "季度绩效")
            doc.accounts.append(Account(id: "life", name: "生活卡", tint: "#0C9586"))
            doc.transactions = [income, bonus]
            var splits = [("salary", 5000.0, "月供预留"), ("life", 3000.0, "日常开销"), ("saving", 2000.0, "定期储蓄")]
            if scenario == "five" {
                doc.accounts += [Account(id: "rent", name: "房租卡", tint: "#CF7837"),
                                 Account(id: "extra", name: "备用卡", tint: "#B05087")]
                splits[0].1 = 2600
                splits += [("rent", 1800, "下月房租"), ("extra", 600, "应急金")]
            }
            let rows = splits.map { key, value, purpose in
                Allocation(id: "flow-" + key, date: income.date, source: "工资", fromAccountId: "salary", toAccountId: key, amount: value, note: purpose)
            }
            _ = doc.replaceSplit(income: income, previous: [], rows: rows, draft: false, today: appState.today)
            let bonusRows = [
                Allocation(id: "flow-bonus-saving", date: bonus.date, source: "绩效", fromAccountId: "salary", toAccountId: "saving", amount: 2200, note: "储蓄"),
                Allocation(id: "flow-bonus-life", date: bonus.date, source: "绩效", fromAccountId: "salary", toAccountId: "life", amount: 1000, note: "生活费")
            ]
            _ = doc.replaceSplit(income: bonus, previous: [], rows: bonusRows, draft: false, today: appState.today)
            var transfer = Transaction(id: "qa-transfer", date: income.date, type: .transfer, category: "转账", accountId: "salary", toAccountId: "life", amount: 3000)
            transfer.sourceAllocation = "flow-life"
            doc.transactions.append(transfer)
            doc.plan.loans = [
                Loan(id: "qa-car-loan", name: "车贷", principal: 6621606, installment: 148000, apr: 450, term: 49, start: "2026-10", day: 20, account: "salary"),
                Loan(id: "qa-device-loan", name: "数码消费分期", principal: 600000, installment: 50000, apr: 0, term: 12, start: "2026-09", day: 18, account: "salary")
            ]
            doc.transactions.append(contentsOf: [
                makeLoanPayment(id: "qa-car-p0", date: "2026-10-20", category: "车贷", amount: 1480, note: "车贷第1期", key: "qa-car-loan-0"),
                makeLoanPayment(id: "qa-car-p1", date: "2026-11-20", category: "车贷", amount: 1480, note: "车贷第2期", key: "qa-car-loan-1"),
                makeLoanPayment(id: "qa-dev-p0", date: "2026-09-18", category: "购物", amount: 500, note: "数码分期第1期", key: "qa-device-loan-0"),
                makeLoanPayment(id: "qa-dev-p1", date: "2026-10-18", category: "购物", amount: 500, note: "数码分期第2期", key: "qa-device-loan-1"),
                makeLoanPayment(id: "qa-dev-p2", date: "2026-11-18", category: "购物", amount: 500, note: "数码分期第3期", key: "qa-device-loan-2")
            ])
            appState.homeModuleOrder = scenario == "loans"
                ? [.loans, .allocationFlow, .heroBalance, .budgetAlert]
                : [.allocationFlow, .loans, .heroBalance, .budgetAlert]
            appState.hiddenHomeModules = []
        }
        appState.document = doc
        appState.planResult = try? PlanEngine.run(doc, today: appState.today)
        appState.recalculate()
        let args = ProcessInfo.processInfo.arguments
        if let position = args.firstIndex(of: "--qa-style"), args.indices.contains(position + 1),
           let style = AppThemeStyle(rawValue: args[position + 1]) {
            if style == .frostedWallpaper {
                appState.themeConfig.selectPreset(.alpineMist)
            } else {
                appState.themeConfig.style = style
            }
        }
        if args.contains("--qa-photo") { appState.previewQAWallpaper() }
        if let i = args.firstIndex(of: "--qa-opacity"), args.indices.contains(i + 1), let opacity = Double(args[i + 1]) {
            appState.themeConfig.cardOpacity = max(0.45, min(0.92, opacity))
        }
        if args.contains("--qa-sorted") { appState.ledgerFilter.sortOrder = .amountDesc }
        if args.contains("--qa-batch") { appState.isLedgerSelecting = true }
        if let tabIdx = args.firstIndex(of: "--qa-tab"), args.indices.contains(tabIdx + 1) {
            switch args[tabIdx + 1] {
            case "ledger": appState.selectedTab = .ledger
            case "assets": appState.selectedTab = .assets
            case "budget": appState.selectedTab = .budget
            default: appState.selectedTab = .home
            }
        }
        if args.contains("--qa-focus") { appState.openAssetsFlow(destination: "life") }
        if args.contains("--qa-savings") {
            appState.selectedTab = .assets
            appState.selectedAssetsSegment = .goals
        }
        if args.contains("--qa-filter") {
            appState.jumpToLedger(category: "交通", type: .expense)
            appState.ledgerFilter.fromBudget = true
            appState.ledgerFilter.throughDate = appState.today
        }
        if args.contains("--qa-settings") {
            appState.activeSheet = .settings
        } else if args.contains("--qa-themes") {
            appState.activeSheet = .themeStudio
        } else if args.contains("--qa-entry") {
            appState.activeSheet = .quickEntry(editing: nil, initialType: .expense)
        }
    }
    #endif
}
