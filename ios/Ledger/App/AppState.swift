import Foundation
import SwiftUI
import Observation
import UIKit

public enum AppTab: String, CaseIterable, Hashable, Sendable {
    case home = "总览"
    case ledger = "明细"
    case assets = "资产"
    case budget = "预算"
}

public struct PendingImport: Identifiable, Sendable {
    public let id = UUID()
    public let incoming: LedgerDocument
    public let diff: ImportDiff
}

public enum ActiveSheet: Identifiable {
    case quickEntry(editing: Transaction?, initialType: TransactionType?)
    case accountEditor(Account?)
    case allocationEditor(Allocation?, defaultYear: Int? = nil, defaultMonth: Int? = nil)
    case goalEditor(SavingsGoal?)
    case settings
    case templatesAndRecurring
    case homeLayout
    case themeStudio

    public var id: String {
        switch self {
        case .quickEntry(let tx, let type): return "entry-\(tx?.id ?? "new")-\(type?.rawValue ?? "default")"
        case .accountEditor(let acc): return "acc-\(acc?.id ?? "new")"
        case .allocationEditor(let al, let y, let m): return "al-\(al?.id ?? "new")-\(y ?? 0)-\(m ?? 0)"
        case .goalEditor(let g): return "goal-\(g?.id ?? "new")"
        case .settings: return "settings"
        case .templatesAndRecurring: return "templates"
        case .homeLayout: return "homeLayout"
        case .themeStudio: return "themeStudio"
        }
    }
}

@MainActor
@Observable
public final class AppState {
    public var document: LedgerDocument = LedgerDocument.empty()
    public var selectedTab: AppTab = .home
    public var selectedYear: Int
    public var selectedMonth: Int
    public var ledgerFilter: LedgerFilter
    public var activeSheet: ActiveSheet?
    public var pendingImport: PendingImport?
    public var showFileImporter = false
    public var toast: ToastMessage?
    public var isLoaded = false
    public var isLedgerSelecting = false
    public var loadError: String?
    public var saveStatusText = "已同步"

    // Privacy & preferences stored in UserDefaults
    public var hideAmounts: Bool {
        didSet { UserDefaults.standard.set(hideAmounts, forKey: Keys.hideAmounts) }
    }
    public var isLockEnabled: Bool {
        didSet { UserDefaults.standard.set(isLockEnabled, forKey: Keys.lockEnabled) }
    }
    public var lastUsedAccountId: String {
        didSet { UserDefaults.standard.set(lastUsedAccountId, forKey: Keys.lastAccountId) }
    }
    public var lastUsedTypeRaw: String {
        didSet { UserDefaults.standard.set(lastUsedTypeRaw, forKey: Keys.lastType) }
    }
    public var themeConfig: ThemeConfiguration {
        didSet { persistThemeConfig() }
    }
    public var customWallpaperImage: UIImage?
    public var homeModuleOrder: [HomeModuleID] {
        didSet { persistHomeLayout() }
    }
    public var hiddenHomeModules: Set<HomeModuleID> {
        didSet { persistHomeLayout() }
    }
    public var isUnlocked = true
    public var isSceneInactive = false

    private let store: LedgerStore
    private var saveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var undoSnapshot: LedgerDocument?
    private var lastKnownDiskModDate: Date?

    private enum Keys {
        static let hideAmounts = "ledger.pref.hideAmounts"
        static let lockEnabled = "ledger.pref.lockEnabled"
        static let lastAccountId = "ledger.pref.lastAccountId"
        static let lastType = "ledger.pref.lastType"
        static let themeStyle = "ledger.theme.style"
        static let themeAppearance = "ledger.theme.appearance"
        static let themeBuiltinWallpaper = "ledger.theme.builtinWallpaper"
        static let themeBlur = "ledger.theme.blur"
        static let themeDim = "ledger.theme.dim"
        static let themeCardOpacity = "ledger.theme.cardOpacity"
        static let homeOrder = "ledger.home.order"
        static let homeHidden = "ledger.home.hidden"
    }

    public init(store: LedgerStore = .shared) {
        self.store = store
        let now = Date()
        let y = Calendar.current.component(.year, from: now)
        let m = Calendar.current.component(.month, from: now)
        self.selectedYear = y
        self.selectedMonth = m
        self.ledgerFilter = LedgerFilter(year: y, month: m)
        self.hideAmounts = UserDefaults.standard.bool(forKey: Keys.hideAmounts)
        let lockOn = UserDefaults.standard.bool(forKey: Keys.lockEnabled)
        self.isLockEnabled = lockOn
        self.isUnlocked = !lockOn
        self.lastUsedAccountId = UserDefaults.standard.string(forKey: Keys.lastAccountId) ?? ""
        self.lastUsedTypeRaw = UserDefaults.standard.string(forKey: Keys.lastType) ?? TransactionType.expense.rawValue

        let defaults = UserDefaults.standard
        let style = AppThemeStyle(rawValue: defaults.string(forKey: Keys.themeStyle) ?? "") ?? .defaultAura
        let appearance = AppAppearanceMode(rawValue: defaults.string(forKey: Keys.themeAppearance) ?? "") ?? .system
        let preset = BuiltinWallpaperPreset(rawValue: defaults.string(forKey: Keys.themeBuiltinWallpaper) ?? "") ?? .alpineMist
        let blur = defaults.object(forKey: Keys.themeBlur) != nil ? defaults.double(forKey: Keys.themeBlur) : 14
        let dim = defaults.object(forKey: Keys.themeDim) != nil ? defaults.double(forKey: Keys.themeDim) : 0.22
        let opacity = defaults.object(forKey: Keys.themeCardOpacity) != nil ? defaults.double(forKey: Keys.themeCardOpacity) : 0.68
        let loadedImg = WallpaperStore.loadUIImage()
        self.customWallpaperImage = loadedImg
        self.themeConfig = ThemeConfiguration(
            style: style,
            appearance: appearance,
            builtinWallpaper: preset,
            hasCustomWallpaper: loadedImg != nil,
            wallpaperBlur: blur,
            wallpaperDim: dim,
            cardOpacity: opacity
        )

        let savedOrderRaw = defaults.stringArray(forKey: Keys.homeOrder) ?? []
        let parsedOrder = savedOrderRaw.compactMap(HomeModuleID.init(rawValue:))
        self.homeModuleOrder = HomeModuleID.sanitize(parsedOrder)
        let savedHiddenRaw = defaults.stringArray(forKey: Keys.homeHidden) ?? []
        self.hiddenHomeModules = Set(savedHiddenRaw.compactMap(HomeModuleID.init(rawValue:)))
    }

    private func persistThemeConfig() {
        let d = UserDefaults.standard
        d.set(themeConfig.style.rawValue, forKey: Keys.themeStyle)
        d.set(themeConfig.appearance.rawValue, forKey: Keys.themeAppearance)
        d.set(themeConfig.builtinWallpaper.rawValue, forKey: Keys.themeBuiltinWallpaper)
        d.set(themeConfig.wallpaperBlur, forKey: Keys.themeBlur)
        d.set(themeConfig.wallpaperDim, forKey: Keys.themeDim)
        d.set(themeConfig.cardOpacity, forKey: Keys.themeCardOpacity)
    }

    private func persistHomeLayout() {
        let d = UserDefaults.standard
        d.set(homeModuleOrder.map(\.rawValue), forKey: Keys.homeOrder)
        d.set(hiddenHomeModules.map(\.rawValue), forKey: Keys.homeHidden)
    }

    public func setCustomWallpaper(data: Data) {
        if let saved = WallpaperStore.saveImageData(data) {
            customWallpaperImage = saved
            themeConfig.hasCustomWallpaper = true
            themeConfig.style = .frostedWallpaper
            Haptics.success()
            showToast("已应用自定义背景")
        } else {
            showToast("无法读取所选图片", isError: true)
        }
    }

    public func clearCustomWallpaper() {
        WallpaperStore.remove()
        customWallpaperImage = nil
        themeConfig.hasCustomWallpaper = false
        Haptics.selection()
        showToast("已切回内置风景背景")
    }

    public func moveHomeModules(from source: IndexSet, to destination: Int) {
        homeModuleOrder.move(fromOffsets: source, toOffset: destination)
        Haptics.selection()
    }

    public func toggleHomeModule(_ id: HomeModuleID) {
        if hiddenHomeModules.contains(id) {
            hiddenHomeModules.remove(id)
        } else {
            guard homeModuleOrder.count - hiddenHomeModules.count > 1 else {
                showToast("至少保留 1 个总览板块", isError: true)
                return
            }
            hiddenHomeModules.insert(id)
        }
        Haptics.selection()
    }

    public func resetHomeLayout() {
        homeModuleOrder = HomeModuleID.defaultOrder
        hiddenHomeModules = []
        Haptics.success()
        showToast("已恢复默认总览布局")
    }

    // MARK: - Lifecycle & Persistence

    public func loadInitialData() async {
        do {
            let loaded = try await store.load()
            self.document = loaded
            self.lastKnownDiskModDate = await store.ledgerModificationDate()
            self.loadError = nil
            self.isLoaded = true
            self.saveStatusText = "已就绪"
        } catch {
            self.loadError = error.localizedDescription
            self.isLoaded = true
            showToast(error.localizedDescription, isError: true)
        }
    }

    /// Safely reloads from disk ONLY if no local save is pending and the file was modified externally (e.g. via App Intents).
    public func reloadIfExternallyModified() async {
        guard saveTask == nil else { return }
        let diskMod = await store.ledgerModificationDate()
        if let diskMod, let known = lastKnownDiskModDate, diskMod <= known {
            return
        }
        guard diskMod != nil else { return }
        do {
            self.document = try await store.load()
            self.lastKnownDiskModDate = diskMod
            self.saveStatusText = "已同步"
        } catch {
            showToast("重新读取失败：\(error.localizedDescription)", isError: true)
        }
    }

    public func flushPendingSave() async {
        saveTask?.cancel()
        saveTask = nil
        do {
            try await store.save(document)
            self.lastKnownDiskModDate = await store.ledgerModificationDate()
            saveStatusText = "已保存"
        } catch {
            saveStatusText = "保存失败"
            showToast("保存失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func scheduleSave() {
        saveStatusText = "保存中…"
        saveTask?.cancel()
        let snapshot = document
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            do {
                try await self?.store.save(snapshot)
                self?.lastKnownDiskModDate = await self?.store.ledgerModificationDate()
                self?.saveTask = nil
                self?.saveStatusText = "已保存"
            } catch {
                self?.saveTask = nil
                self?.saveStatusText = "保存失败"
                self?.showToast("保存失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    public func syncPeriodToFilter() {
        ledgerFilter.year = selectedYear
        ledgerFilter.month = selectedMonth
    }

    // MARK: - Toast & Undo

    public func showToast(_ text: String, isError: Bool = false, canUndo: Bool = false, jumpToYear: Int? = nil, jumpToMonth: Int? = nil) {
        toastTask?.cancel()
        toast = ToastMessage(text: text, isError: isError, canUndo: canUndo, jumpToYear: jumpToYear, jumpToMonth: jumpToMonth)
        let duration: Duration = canUndo ? .seconds(5) : .seconds(2.6)
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self?.toast = nil
            }
            if canUndo {
                self?.undoSnapshot = nil
            }
        }
    }

    public func performUndo() {
        guard let previous = undoSnapshot else { return }
        undoSnapshot = nil
        document = previous
        scheduleSave()
        Haptics.success()
        showToast("已撤销上次操作")
    }

    // MARK: - Transactions CRUD

    public func upsertTransaction(_ tx: Transaction) {
        var row = tx
        row.updatedAt = Date().timeIntervalSince1970
        if row.createdAt == nil { row.createdAt = row.updatedAt }

        // Auto-ensure category exists in document.
        switch row.type {
        case .income:
            if !row.category.isEmpty && !document.incomeCategories.contains(row.category) {
                document.incomeCategories.append(row.category)
            }
        case .expense:
            if !row.category.isEmpty && !document.expenseCategories.contains(where: { $0.name == row.category }) {
                document.expenseCategories.append(ExpenseCategory(name: row.category, budget: 0))
            }
        case .transfer:
            break
        }

        let isEdit: Bool
        if let idx = document.transactions.firstIndex(where: { $0.id == row.id }) {
            document.transactions[idx] = row
            isEdit = true
        } else {
            document.transactions.append(row)
            isEdit = false
        }

        lastUsedAccountId = row.accountId
        lastUsedTypeRaw = row.type.rawValue
        scheduleSave()
        Haptics.success()

        let txYear = LedgerDate.year(of: row.date)
        let txMonth = LedgerDate.month(of: row.date)
        let outsidePeriod = !LedgerCalculator.inPeriod(iso: row.date, year: selectedYear, month: selectedMonth)
        if !isEdit && outsidePeriod && txYear > 0 && txMonth > 0 {
            showToast("已记入 \(String(txYear))年\(txMonth)月 \(MoneyMath.format(row.amount))", jumpToYear: txYear, jumpToMonth: txMonth)
        } else {
            showToast(isEdit ? "已更新流水" : "已记下 \(MoneyMath.format(row.amount))")
        }
    }

    public func deleteTransaction(id: String) {
        guard let idx = document.transactions.firstIndex(where: { $0.id == id }) else { return }
        undoSnapshot = document
        let removed = document.transactions.remove(at: idx)
        document.deletedIds[id] = Date().timeIntervalSince1970
        scheduleSave()
        Haptics.warning()
        showToast("已删除「\(removed.category)」", canUndo: true)
    }

    public func toggleTransactionInclude(id: String) {
        guard let idx = document.transactions.firstIndex(where: { $0.id == id }) else { return }
        document.transactions[idx].include.toggle()
        document.transactions[idx].updatedAt = Date().timeIntervalSince1970
        let included = document.transactions[idx].include
        scheduleSave()
        Haptics.selection()
        showToast(included ? "已改为计入汇总" : "已改为不计入汇总")
    }

    public func duplicateTransaction(_ tx: Transaction) {
        var copy = tx
        copy.id = "tx-" + UUID().uuidString.lowercased()
        copy.date = LedgerDate.todayISO()
        copy.createdAt = Date().timeIntervalSince1970
        copy.updatedAt = copy.createdAt
        copy.reimbursedAmount = nil
        copy.refundForTxId = nil
        if copy.reimburseStatus == .reimbursed { copy.reimburseStatus = nil }
        upsertTransaction(copy)
    }

    // MARK: - C5 Reimbursement & Refund Actions

    public func togglePendingReimburse(id: String) {
        guard let idx = document.transactions.firstIndex(where: { $0.id == id }),
              document.transactions[idx].type == .expense else { return }
        let isNowPending = document.transactions[idx].reimburseStatus != .pending
        document.transactions[idx].reimburseStatus = isNowPending ? .pending : nil
        document.transactions[idx].updatedAt = Date().timeIntervalSince1970
        scheduleSave()
        Haptics.selection()
        showToast(isNowPending ? "已标记为「待报销」" : "已取消「待报销」标记")
    }

    public func settleReimbursement(originalTxId: String, amount: Double, accountId: String, dateISO: String, note: String) {
        guard let idx = document.transactions.firstIndex(where: { $0.id == originalTxId }),
              document.transactions[idx].type == .expense else { return }
        let safeAmount = MoneyMath.round2(amount)
        guard safeAmount > 0, !accountId.isEmpty else { return }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        let original = document.transactions[idx]
        document.transactions[idx].reimburseStatus = .reimbursed
        document.transactions[idx].reimbursedAmount = MoneyMath.round2((original.reimbursedAmount ?? 0) + safeAmount)
        document.transactions[idx].updatedAt = now

        let catName = "报销入账"
        if !document.incomeCategories.contains(catName) {
            document.incomeCategories.append(catName)
        }
        let inflow = Transaction(
            date: dateISO,
            type: .income,
            category: catName,
            accountId: accountId,
            amount: safeAmount,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            include: true,
            createdAt: now,
            updatedAt: now,
            refundForTxId: original.id,
            offsetExpenseCategory: original.category
        )
        document.transactions.append(inflow)
        scheduleSave()
        Haptics.success()
        showToast("已报销入账 \(MoneyMath.format(safeAmount))，已冲抵「\(original.category)」", canUndo: true)
    }

    public func recordRefund(originalTxId: String, amount: Double, accountId: String, dateISO: String, note: String) {
        guard let idx = document.transactions.firstIndex(where: { $0.id == originalTxId }),
              document.transactions[idx].type == .expense else { return }
        let safeAmount = MoneyMath.round2(amount)
        guard safeAmount > 0, !accountId.isEmpty else { return }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        let original = document.transactions[idx]
        document.transactions[idx].reimbursedAmount = MoneyMath.round2((original.reimbursedAmount ?? 0) + safeAmount)
        document.transactions[idx].updatedAt = now

        let catName = "退款"
        if !document.incomeCategories.contains(catName) {
            document.incomeCategories.append(catName)
        }
        let refundTx = Transaction(
            date: dateISO,
            type: .income,
            category: catName,
            accountId: accountId,
            amount: safeAmount,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            include: true,
            createdAt: now,
            updatedAt: now,
            refundForTxId: original.id,
            offsetExpenseCategory: original.category
        )
        document.transactions.append(refundTx)
        scheduleSave()
        Haptics.success()
        showToast("已记退款 \(MoneyMath.format(safeAmount))，已冲抵「\(original.category)」", canUndo: true)
    }

    // MARK: - C7 Batch Transaction Operations

    public func batchDeleteTransactions(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        var removedCount = 0
        document.transactions.removeAll { tx in
            if ids.contains(tx.id) {
                document.deletedIds[tx.id] = now
                removedCount += 1
                return true
            }
            return false
        }
        guard removedCount > 0 else { return }
        scheduleSave()
        Haptics.warning()
        showToast("已批量删除 \(removedCount) 笔流水", canUndo: true)
    }

    public func batchUpdateCategory(ids: Set<String>, category: String, forType: TransactionType) {
        let trimmed = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ids.isEmpty, !trimmed.isEmpty, forType != .transfer else { return }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        var updated = 0
        for i in document.transactions.indices where ids.contains(document.transactions[i].id) && document.transactions[i].type == forType {
            document.transactions[i].category = trimmed
            document.transactions[i].updatedAt = now
            updated += 1
        }
        guard updated > 0 else {
            showToast("所选流水中没有可修改的\(forType.title)记录", isError: true)
            return
        }
        scheduleSave()
        Haptics.success()
        showToast("已批量修改 \(updated) 笔分类为「\(trimmed)」", canUndo: true)
    }

    public func batchUpdateAccount(ids: Set<String>, accountId: String) {
        guard !ids.isEmpty, !accountId.isEmpty else { return }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        var updated = 0
        for i in document.transactions.indices where ids.contains(document.transactions[i].id) {
            if document.transactions[i].type == .transfer && document.transactions[i].toAccountId == accountId {
                continue
            }
            document.transactions[i].accountId = accountId
            document.transactions[i].updatedAt = now
            updated += 1
        }
        guard updated > 0 else { return }
        let accName = document.account(by: accountId)?.name ?? "目标账户"
        scheduleSave()
        Haptics.success()
        showToast("已批量修改 \(updated) 笔账户为「\(accName)」", canUndo: true)
    }

    public func batchUpdateInclude(ids: Set<String>, include: Bool) {
        guard !ids.isEmpty else { return }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        var updated = 0
        for i in document.transactions.indices where ids.contains(document.transactions[i].id) {
            document.transactions[i].include = include
            document.transactions[i].updatedAt = now
            updated += 1
        }
        guard updated > 0 else { return }
        scheduleSave()
        Haptics.selection()
        showToast(include ? "已将 \(updated) 笔设为计入汇总" : "已将 \(updated) 笔设为不计入汇总", canUndo: true)
    }

    public func batchSetReimburseStatus(ids: Set<String>, status: ReimburseStatus?) {
        guard !ids.isEmpty else { return }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        var updated = 0
        for i in document.transactions.indices where ids.contains(document.transactions[i].id) && document.transactions[i].type == .expense {
            document.transactions[i].reimburseStatus = status
            document.transactions[i].updatedAt = now
            updated += 1
        }
        guard updated > 0 else {
            showToast("所选流水中没有支出记录", isError: true)
            return
        }
        scheduleSave()
        Haptics.selection()
        let label = status?.title ?? "普通支出"
        showToast("已将 \(updated) 笔支出设为「\(label)」", canUndo: true)
    }

    // MARK: - Accounts CRUD

    public func upsertAccount(_ account: Account) {
        if let idx = document.accounts.firstIndex(where: { $0.id == account.id }) {
            document.accounts[idx] = account
            showToast("已更新账户「\(account.name)」")
        } else {
            document.accounts.append(account)
            if lastUsedAccountId.isEmpty { lastUsedAccountId = account.id }
            showToast("已添加账户「\(account.name)」")
        }
        scheduleSave()
        Haptics.success()
    }

    public func archiveAccount(id: String, archived: Bool) {
        guard let idx = document.accounts.firstIndex(where: { $0.id == id }) else { return }
        document.accounts[idx].archived = archived
        scheduleSave()
        Haptics.selection()
        showToast(archived ? "已归档账户（历史流水保留）" : "已恢复使用该账户")
    }

    public func deleteAccount(id: String) {
        let used = document.transactions.contains { $0.accountId == id || $0.toAccountId == id }
            || document.allocations.contains { $0.fromAccountId == id || $0.toAccountId == id }
        if used {
            archiveAccount(id: id, archived: true)
            return
        }
        undoSnapshot = document
        document.accounts.removeAll { $0.id == id }
        scheduleSave()
        Haptics.warning()
        showToast("已删除账户", canUndo: true)
    }

    // MARK: - Allocations CRUD

    public func upsertAllocation(_ allocation: Allocation) {
        let isEdit: Bool
        if let idx = document.allocations.firstIndex(where: { $0.id == allocation.id }) {
            document.allocations[idx] = allocation
            isEdit = true
        } else {
            document.allocations.append(allocation)
            isEdit = false
        }
        scheduleSave()
        Haptics.success()

        let alY = LedgerDate.year(of: allocation.date)
        let alM = LedgerDate.month(of: allocation.date)
        if !isEdit && !LedgerCalculator.inPeriod(iso: allocation.date, year: selectedYear, month: selectedMonth) && alY > 0 && alM > 0 {
            showToast("已记入 \(String(alY))年\(alM)月 资金分配", jumpToYear: alY, jumpToMonth: alM)
        } else {
            showToast(isEdit ? "已更新资金分配" : "已记录资金分配")
        }
    }

    public func deleteAllocation(id: String) {
        undoSnapshot = document
        document.allocations.removeAll { $0.id == id }
        document.deletedIds[id] = Date().timeIntervalSince1970
        scheduleSave()
        Haptics.warning()
        showToast("已删除资金分配", canUndo: true)
    }

    // MARK: - Goals CRUD

    public func upsertGoal(_ goal: SavingsGoal) {
        if let idx = document.goals.firstIndex(where: { $0.id == goal.id }) {
            document.goals[idx] = goal
            showToast("已更新目标")
        } else {
            document.goals.append(goal)
            showToast("已新增储蓄目标")
        }
        scheduleSave()
        Haptics.success()
    }

    public func deleteGoal(id: String) {
        undoSnapshot = document
        document.goals.removeAll { $0.id == id }
        document.deletedIds[id] = Date().timeIntervalSince1970
        scheduleSave()
        Haptics.warning()
        showToast("已删除储蓄目标", canUndo: true)
    }

    // MARK: - Categories & Budgets

    public func addExpenseCategory(name: String, budget: Double = 0) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !document.expenseCategories.contains(where: { $0.name == trimmed }) else {
            showToast("已存在同名支出分类", isError: true)
            return
        }
        document.expenseCategories.append(ExpenseCategory(name: trimmed, budget: budget))
        scheduleSave()
        Haptics.success()
    }

    public func addIncomeCategory(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !document.incomeCategories.contains(trimmed) else {
            showToast("已存在同名收入分类", isError: true)
            return
        }
        document.incomeCategories.append(trimmed)
        scheduleSave()
        Haptics.success()
    }

    public func renameExpenseCategory(oldName: String, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != oldName else { return }
        guard !document.expenseCategories.contains(where: { $0.name == trimmed }) else {
            showToast("已存在同名分类", isError: true)
            return
        }
        if let idx = document.expenseCategories.firstIndex(where: { $0.name == oldName }) {
            document.expenseCategories[idx].name = trimmed
        }
        if let style = document.categoryStyles.removeValue(forKey: oldName) {
            document.categoryStyles[trimmed] = style
        }
        for i in document.transactions.indices {
            if document.transactions[i].type == .expense && document.transactions[i].category == oldName {
                document.transactions[i].category = trimmed
            }
            if document.transactions[i].offsetExpenseCategory == oldName {
                document.transactions[i].offsetExpenseCategory = trimmed
            }
        }
        scheduleSave()
    }

    public func renameIncomeCategory(oldName: String, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != oldName else { return }
        guard !document.incomeCategories.contains(trimmed) else {
            showToast("已存在同名分类", isError: true)
            return
        }
        if let idx = document.incomeCategories.firstIndex(of: oldName) {
            document.incomeCategories[idx] = trimmed
        }
        if let style = document.categoryStyles.removeValue(forKey: oldName) {
            document.categoryStyles[trimmed] = style
        }
        for i in document.transactions.indices where document.transactions[i].type == .income && document.transactions[i].category == oldName {
            document.transactions[i].category = trimmed
        }
        for i in document.allocations.indices where document.allocations[i].source == oldName {
            document.allocations[i].source = trimmed
        }
        scheduleSave()
    }

    public func updateCategoryStyle(name: String, style: CategoryStyle) {
        document.categoryStyles[name] = style
        scheduleSave()
        Haptics.selection()
    }

    public func updateCategoryBudget(name: String, budget: Double) {
        let safeBudget = MoneyMath.round2(max(0, budget))
        if let idx = document.expenseCategories.firstIndex(where: { $0.name == name }) {
            document.expenseCategories[idx].budget = safeBudget
        } else {
            document.expenseCategories.append(ExpenseCategory(name: name, budget: safeBudget))
        }
        scheduleSave()
        Haptics.selection()
    }

    public func deleteExpenseCategory(name: String) {
        undoSnapshot = document
        document.expenseCategories.removeAll { $0.name == name }
        scheduleSave()
        Haptics.warning()
        showToast("已删除分类「\(name)」（旧流水保留原名）", canUndo: true)
    }

    public func deleteIncomeCategory(name: String) {
        undoSnapshot = document
        document.incomeCategories.removeAll { $0 == name }
        scheduleSave()
        Haptics.warning()
        showToast("已删除分类「\(name)」（旧流水保留原名）", canUndo: true)
    }

    public func setHidePing(_ value: Bool) {
        document.settings.hidePing = value
        scheduleSave()
    }

    public func setMonthlyTotalBudget(_ amount: Double?) {
        if let val = amount, val > 0 {
            let rounded = MoneyMath.round2(val)
            document.settings.monthlyTotalBudget = rounded
            scheduleSave()
            Haptics.success()
            showToast("已设置月度总预算 \(MoneyMath.format(rounded))")
        } else {
            document.settings.monthlyTotalBudget = nil
            scheduleSave()
            Haptics.selection()
            showToast("已恢复按各分类预算自动汇总")
        }
    }

    // MARK: - Templates & Recurring Rules

    public func upsertTemplate(_ tpl: TransactionTemplate) {
        if let idx = document.templates.firstIndex(where: { $0.id == tpl.id }) {
            document.templates[idx] = tpl
        } else {
            document.templates.append(tpl)
        }
        scheduleSave()
        Haptics.success()
    }

    public func deleteTemplate(id: String) {
        document.templates.removeAll { $0.id == id }
        scheduleSave()
    }

    public func upsertRecurringRule(_ rule: RecurringRule) {
        if let idx = document.recurringRules.firstIndex(where: { $0.id == rule.id }) {
            document.recurringRules[idx] = rule
        } else {
            document.recurringRules.append(rule)
        }
        scheduleSave()
        Haptics.success()
    }

    public func deleteRecurringRule(id: String) {
        document.recurringRules.removeAll { $0.id == id }
        scheduleSave()
    }

    public func confirmRecurringRule(_ rule: RecurringRule, now: Date = Date()) {
        let cal = Calendar.current
        let y = cal.component(.year, from: now)
        let m = cal.component(.month, from: now)
        let maxDay = LedgerDate.daysInMonth(year: y, month: m, calendar: cal)
        let iso = String(format: "%04d-%02d-%02d", y, m, min(rule.dayOfMonth, maxDay))
        let ym = String(format: "%04d-%02d", y, m)

        let tx = Transaction(
            date: iso,
            type: rule.type,
            category: rule.category,
            accountId: rule.accountId,
            toAccountId: rule.toAccountId,
            amount: rule.amount,
            note: rule.note.isEmpty ? rule.title : rule.note,
            include: true
        )
        if let idx = document.recurringRules.firstIndex(where: { $0.id == rule.id }) {
            document.recurringRules[idx].lastHandledMonth = ym
        }
        upsertTransaction(tx)
    }

    public func skipRecurringRule(_ rule: RecurringRule, now: Date = Date()) {
        let cal = Calendar.current
        let ym = String(format: "%04d-%02d", cal.component(.year, from: now), cal.component(.month, from: now))
        if let idx = document.recurringRules.firstIndex(where: { $0.id == rule.id }) {
            document.recurringRules[idx].lastHandledMonth = ym
            scheduleSave()
            Haptics.selection()
            showToast("本月已跳过「\(rule.title)」")
        }
    }

    // MARK: - Import, Export, Backups & Reset

    public func handleIncomingFileURL(_ url: URL) {
        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                guard !data.isEmpty else {
                    showToast("文件内容为空", isError: true)
                    return
                }
                try await stageImport(data: data, filename: url.lastPathComponent)
            } catch {
                showToast("读取文件失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    public func stageImport(data: Data, filename: String) async throws {
        let ext = (filename as NSString).pathExtension.lowercased()
        let incoming: LedgerDocument
        if ext == "xlsx" {
            incoming = try XlsxCodec.parse(data: data)
        } else {
            incoming = try await store.decodeDocument(from: data)
        }
        let diff = LedgerStore.analyzeImport(incoming: incoming, current: document, sourceName: filename)
        pendingImport = PendingImport(incoming: incoming, diff: diff)
    }

    public func applyPendingImport(mode: ImportMode) async {
        guard let pending = pendingImport else { return }
        do {
            if !document.transactions.isEmpty || !document.accounts.isEmpty {
                _ = try await store.createBackup(reason: "导入前备份", document: document)
            }
            switch mode {
            case .merge:
                document = LedgerStore.merge(incoming: pending.incoming, into: document)
            case .overwrite:
                document = pending.incoming
            }
            try await store.save(document, autoDailySnapshot: false)
            self.lastKnownDiskModDate = await store.ledgerModificationDate()
            pendingImport = nil
            // Jump to the latest transaction's month if current period has no records.
            if let latest = LedgerCalculator.sortNewestFirst(document.transactions).first {
                let y = LedgerDate.year(of: latest.date)
                let m = LedgerDate.month(of: latest.date)
                if y > 0 && m > 0 {
                    selectedYear = y
                    selectedMonth = m
                    syncPeriodToFilter()
                }
            }
            Haptics.success()
            showToast(mode == .merge ? "已智能合并 \(pending.diff.newTransactionsCount) 笔新流水" : "已导入并自动备份旧账本")
        } catch {
            showToast("导入保存失败：\(error.localizedDescription)", isError: true)
        }
    }

    public func exportJSONData() async throws -> Data {
        await flushPendingSave()
        return try await store.encodeDocument(document)
    }

    public func exportXLSXData() async throws -> Data {
        await flushPendingSave()
        return try XlsxCodec.build(document: document)
    }

    public func listBackups() async -> [BackupInfo] {
        await store.listBackups()
    }

    public func createManualBackup() async {
        do {
            _ = try await store.createBackup(reason: "手动备份", document: document)
            Haptics.success()
            showToast("已创建本地快照")
        } catch {
            showToast("创建快照失败：\(error.localizedDescription)", isError: true)
        }
    }

    public func restoreBackup(_ info: BackupInfo) async {
        do {
            _ = try await store.createBackup(reason: "恢复前备份", document: document)
            let restored = try await store.loadBackup(info)
            document = restored
            try await store.save(restored, autoDailySnapshot: false)
            Haptics.success()
            showToast("已恢复到所选快照")
        } catch {
            showToast("恢复快照失败：\(error.localizedDescription)", isError: true)
        }
    }

    public func deleteBackup(_ info: BackupInfo) async {
        try? await store.deleteBackup(info)
    }

    public func resetToEmpty() async {
        do {
            if !document.transactions.isEmpty || !document.accounts.isEmpty {
                _ = try await store.createBackup(reason: "清空前备份", document: document)
            }
            document = LedgerDocument.empty()
            try await store.save(document, autoDailySnapshot: false)
            Haptics.warning()
            showToast("已清空为空白账本（原数据已备份）")
        } catch {
            showToast("清空失败：\(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Navigation Helpers

    public func jumpToLedger(category: String? = nil, accountId: String? = nil, type: LedgerTypeFilter = .all, ignorePeriod: Bool = false) {
        ledgerFilter = LedgerFilter(
            year: selectedYear,
            month: selectedMonth,
            query: "",
            type: type,
            accountId: accountId,
            category: category,
            sortOrder: ledgerFilter.sortOrder,
            ignorePeriod: ignorePeriod
        )
        selectedTab = .ledger
    }
}
