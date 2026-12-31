import Foundation
import SwiftUI
import Observation
import AppKit
import UniformTypeIdentifiers

public enum AppTab: String, CaseIterable, Hashable, Sendable {
    case home = "总览"
    case ledger = "明细"
    case assets = "资产"
    case budget = "预算"
}

public enum SaveBannerState: Equatable, Sendable {
    case idle
    case saving
    case saved
    case failed(String)
}

public struct DeletedFixedBillNotice: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let ruleId: String
    public let ruleTitle: String
    public let month: String
    public let isDeleted: Bool

    public init(ruleId: String, ruleTitle: String, month: String, isDeleted: Bool = true) {
        self.ruleId = ruleId
        self.ruleTitle = ruleTitle
        self.month = month
        self.isDeleted = isDeleted
    }
}

public struct PendingImport: Identifiable, Sendable {
    public let id: UUID
    public let incoming: LedgerDocument
    public let diff: ImportDiff
    let original: LedgerDocument
    let merged: LedgerDocument
    let bookID: String
    let baseRevision: Int
    let baseDiskBaseline: LedgerDocument
    public let refreshedNotice: String?

    init(
        id: UUID = UUID(),
        incoming: LedgerDocument,
        diff: ImportDiff,
        original: LedgerDocument,
        merged: LedgerDocument,
        bookID: String,
        baseRevision: Int,
        baseDiskBaseline: LedgerDocument,
        refreshedNotice: String? = nil
    ) {
        self.id = id
        self.incoming = incoming
        self.diff = diff
        self.original = original
        self.merged = merged
        self.bookID = bookID
        self.baseRevision = baseRevision
        self.baseDiskBaseline = baseDiskBaseline
        self.refreshedNotice = refreshedNotice
    }
}

public enum ActiveSheet: Identifiable {
    case quickEntry(editing: Transaction?, initialType: TransactionType?)
    case incomePlans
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
        case .incomePlans: return "income-plans"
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
    @ObservationIgnored var desktopCache = DesktopCache()
    public var document: LedgerDocument = LedgerDocument.empty() {
        didSet { desktopCache = DesktopCache() }
    }
    public var selectedSection: MacSection = .home
    public var selectedTab: AppTab {
        get { AppTab(rawValue: selectedSection.rawValue) ?? .home }
        set { selectedSection = MacSection(rawValue: newValue.rawValue) ?? .home }
    }
    public var focusSearchTrigger = 0
    public var lastIPhoneAddress: String = "" {
        didSet { userDefaults.set(lastIPhoneAddress, forKey: "ledgermac.pref.lastIPhoneAddress") }
    }
    var canUndo: Bool { undoSnapshot != nil }
    var isSaving: Bool { dirty || writing || replacing }
    var canUseBook: Bool { isLoaded && isUnlocked && loadError == nil && !replacing }
    
    public var selectedYear: Int
    public var selectedMonth: Int
    public var ledgerFilter: LedgerFilter
    public var activeSheet: ActiveSheet?
    public var pendingImport: PendingImport?
    var lastImportID: UUID?
    var lastFailedImportID: UUID?
    var importFailure: String?
    func importStatus(_ id: String) -> String {
        if lastImportID?.uuidString == id { return "已写入" }
        guard pendingImport?.id.uuidString == id else { return "已取消" }
        if lastFailedImportID?.uuidString == id { return "写入失败，请在 Mac 查看原因" }
        return "等待 Mac 确认"
    }
    public var showFileImporter = false
    public var toast: ToastMessage?
    public var isLoaded = false
    public var isLedgerSelecting = false
    public var loadError: String?
    public var saveStatusText = "已同步"
    public var saveBannerState: SaveBannerState = .idle
    public var deletedFixedBillNotice: DeletedFixedBillNotice?
    public var includePlannedInReports: Bool = false

    // Privacy & preferences stored in UserDefaults
    public var hideAmounts: Bool {
        didSet {
            userDefaults.set(hideAmounts, forKey: Keys.hideAmounts)
            refreshNotificationsForPrivacyChange()
        }
    }
    public var isLockEnabled: Bool {
        didSet {
            userDefaults.set(isLockEnabled, forKey: Keys.lockEnabled)
            refreshNotificationsForPrivacyChange()
        }
    }
    public var lastUsedAccountId: String {
        didSet { userDefaults.set(lastUsedAccountId, forKey: Keys.lastAccountId) }
    }
    public var lastUsedTypeRaw: String {
        didSet { userDefaults.set(lastUsedTypeRaw, forKey: Keys.lastType) }
    }
    public var themeConfig: ThemeConfiguration {
        didSet { ThemePreferences.save(themeConfig, to: userDefaults) }
    }
    private(set) var customWallpaperImage: NSImage?
    public var homeModuleOrder: [HomeModuleID] {
        didSet { persistHomeLayout() }
    }
    public var hiddenHomeModules: Set<HomeModuleID> {
        didSet { persistHomeLayout() }
    }
    public var isUnlocked = true
    public var isSceneInactive = false

    private var store: LedgerStore
    private let booksRootDirectory: URL
    private let userDefaults: UserDefaults
    private var baseline = LedgerDocument.empty()
    private var dirty = false
    private var writing = false
    var replacing = false
    private var isStagingImport = false
    var isDirty: Bool { dirty }
    var revision = 0
    var planResultRevision = 0
    var planResult: PlanResult? { didSet { planResultRevision &+= 1 } }
    var planError: String?
    public var notificationStatus: NotificationQueueStatus = .disabledInApp
    public var selectedAssetsSegment: AssetsSegment = .accounts
    var flowDestination: String?
    public var lanSyncStopNonce: Int = 0
    #if LEDGER_TESTING
    private struct IsolatedNotifications: NotificationCenterClient {
        func authorizationState() async -> NotificationAuthState { .notDetermined }
        func pendingIdentifiers(prefix: String) async -> [String] { [] }
        func removePending(identifiers: [String]) async {}
        func add(_ payload: ScheduledNotificationPayload) async throws {}
    }
    public var notificationClient: any NotificationCenterClient = IsolatedNotifications()
    #else
    public var notificationClient: any NotificationCenterClient = SystemNotificationCenterClient()
    #endif
    private let reminderCoordinator = ReminderCoordinator()
    var notificationNowProvider: () -> Date = { Date() }
    var calendarDate: Date?
    var bookID: String
    var bookNames: [String: String]
    public var deletedBooks: [DeletedBookRecord]
    var currentName: String { displayName(forBookId: bookID) }
    var today = LedgerDate.todayISO()
    var isClockPinned = false
    private var planTask: Task<Void,Never>?
    private var saveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var undoSnapshot: LedgerDocument?
    private var lastKnownDiskModDate: Date?

    private enum Keys {
        static let hideAmounts = "ledgermac.pref.hideAmounts"
        static let lockEnabled = "ledgermac.pref.lockEnabled"
        static let lastAccountId = "ledgermac.pref.lastAccountId"
        static let lastType = "ledgermac.pref.lastType"
        static let homeOrder = "ledgermac.home.order"
        static let homeHidden = "ledgermac.home.hidden"
    }

    public init(store: LedgerStore? = nil, booksRootDirectory: URL? = nil, userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.lastIPhoneAddress = userDefaults.string(forKey: "ledgermac.pref.lastIPhoneAddress") ?? ""
        let root = booksRootDirectory ?? BookDirectoryManager.defaultRootDirectory
        self.booksRootDirectory = root
        let deleted = BookDirectoryManager.loadDeletedBooks(from: userDefaults)
        self.deletedBooks = deleted
        let deletedIdSet = Set(deleted.map { UUID(uuidString: $0.id)?.uuidString ?? $0.id })
        var loadedNames = userDefaults.dictionary(forKey: BookDirectoryManager.bookNamesKey) as? [String: String] ?? [:]
        for key in Array(loadedNames.keys) {
            if let canonical = UUID(uuidString: key)?.uuidString, deletedIdSet.contains(canonical) {
                loadedNames.removeValue(forKey: key)
            }
        }
        self.bookNames = loadedNames
        let savedBook = userDefaults.string(forKey: BookDirectoryManager.bookKey) ?? ""
        let canonicalSaved = UUID(uuidString: savedBook)?.uuidString
        let safeBookID = (canonicalSaved != nil && !deletedIdSet.contains(canonicalSaved!)) ? canonicalSaved! : ""
        self.bookID = safeBookID
        if let store {
            self.store = store
        } else if booksRootDirectory != nil {
            self.store = LedgerStore(baseDirectory: BookDirectoryManager.storeDirectory(forBookId: safeBookID, in: root, defaults: userDefaults))
        } else {
            self.store = LedgerStore.current
        }
        let now = Date()
        let y = Calendar.current.component(.year, from: now)
        let m = Calendar.current.component(.month, from: now)
        self.selectedYear = y
        self.selectedMonth = m
        self.ledgerFilter = LedgerFilter(year: y, month: m)
        self.hideAmounts = userDefaults.bool(forKey: Keys.hideAmounts)
        let lockOn = userDefaults.bool(forKey: Keys.lockEnabled)
        self.isLockEnabled = lockOn
        self.isUnlocked = !lockOn
        let defaults = userDefaults
        self.lastUsedAccountId = defaults.string(forKey: Keys.lastAccountId) ?? ""
        self.lastUsedTypeRaw = defaults.string(forKey: Keys.lastType) ?? TransactionType.expense.rawValue

        let wallpaper = (try? WallpaperStore.localURL()).flatMap { NSImage(contentsOfFile: $0.path) }
        self.customWallpaperImage = wallpaper
        self.themeConfig = ThemePreferences.load(from: defaults, photoAvailable: wallpaper != nil)

        let savedOrderRaw = defaults.stringArray(forKey: Keys.homeOrder) ?? []
        let parsedOrder = savedOrderRaw.compactMap(HomeModuleID.init(rawValue:))
        self.homeModuleOrder = HomeModuleID.sanitize(parsedOrder)
        let savedHiddenRaw = defaults.stringArray(forKey: Keys.homeHidden) ?? []
        let hidden = Set(savedHiddenRaw.compactMap(HomeModuleID.init(rawValue:)))
        self.hiddenHomeModules = HomeModuleID.hiddenForUpgrade(order: parsedOrder, hidden: hidden)
    }

    func applyWallpaperJPEG(_ jpeg: Data) throws {
        guard let image = NSImage(data: jpeg) else { throw WallpaperStore.PhotoError.invalidImage }
        try WallpaperStore.save(jpeg, to: WallpaperStore.localURL())
        customWallpaperImage = image
        themeConfig.usePhoto()
    }

    public func accentColor(for scheme: ColorScheme) -> Color {
        themeConfig.style.tint(for: themeConfig.appearance.colorScheme ?? scheme)
    }

    public func onAccentForeground(for scheme: ColorScheme) -> Color {
        themeConfig.style.onTintForeground(for: themeConfig.appearance.colorScheme ?? scheme)
    }

    func clearCustomWallpaper() throws {
        try WallpaperStore.remove(at: WallpaperStore.localURL())
        customWallpaperImage = nil
        themeConfig.hasCustomWallpaper = false
    }

    private func persistHomeLayout() {
        let d = userDefaults
        d.set(homeModuleOrder.map(\.rawValue), forKey: Keys.homeOrder)
        d.set(hiddenHomeModules.map(\.rawValue), forKey: Keys.homeHidden)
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
        hiddenHomeModules = HomeModuleID.defaultHidden
        Haptics.success()
        showToast("已恢复默认总览布局")
    }

    // MARK: - Lifecycle & Persistence

    func recalculate() {
        revision += 1
        let snapshot = document, currentDay = today, token = revision, activeBook = bookID
        let client = notificationClient
        let nowProvider = notificationNowProvider
        let masked = isLockEnabled || hideAmounts
        planTask?.cancel()
        planTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(100))
                let result = try await Task.detached(priority: .userInitiated) {
                    try PlanEngine.run(snapshot, today: currentDay)
                }.value
                guard token == revision, activeBook == bookID, !Task.isCancelled else { return }
                planResult = result
                planError = nil
                let status = await reminderCoordinator.refresh(
                    snapshot,
                    result: result,
                    bookId: activeBook,
                    now: nowProvider(),
                    client: client,
                    privacyMasked: masked
                )
                guard token == revision, activeBook == bookID, !Task.isCancelled else { return }
                if let status {
                    notificationStatus = status
                }
            } catch {
                if !Task.isCancelled && token == revision && activeBook == bookID {
                    planResult = nil
                    planError = error.localizedDescription
                }
            }
        }
    }

    private func refreshNotificationsForPrivacyChange() {
        Task { await refreshNotificationStatus() }
    }

    public func refreshNotificationStatus() async {
        guard isLoaded, let res = planResult else { return }
        let snapshot = document
        let activeBook = bookID
        let token = revision
        let client = notificationClient
        let now = notificationNowProvider()
        let masked = isLockEnabled || hideAmounts
        let status = await reminderCoordinator.refresh(
            snapshot,
            result: res,
            bookId: activeBook,
            now: now,
            client: client,
            privacyMasked: masked
        )
        guard token == revision, activeBook == bookID else { return }
        if let status {
            notificationStatus = status
        }
    }

    func changePlan(_ action: (inout FinancePlan) -> Void) {
        let now = Date().timeIntervalSince1970
        action(&document.plan)
        document.plan.revisions["planCore"] = now
        document.plan.revisions["plan"] = now
        scheduleSave()
    }

    func changeNotificationPrefs(_ action: (inout FinancePlan) -> Void) {
        let now = Date().timeIntervalSince1970
        action(&document.plan)
        document.plan.revisions["notify"] = now
        scheduleSave()
    }

    func upsertLoan(_ loan: Loan) {
        let now = Date().timeIntervalSince1970
        if let idx = document.plan.loans.firstIndex(where: { $0.id == loan.id }) {
            document.plan.loans[idx] = loan
        } else {
            document.plan.loans.append(loan)
        }
        document.plan.revisions["loan:\(loan.id)"] = now
        document.deletedIds.removeValue(forKey: loan.id)
        scheduleSave()
    }

    func deleteLoan(id: String) {
        let now = Date().timeIntervalSince1970
        document.plan.loans.removeAll { $0.id == id }
        document.deletedIds[id] = now
        scheduleSave()
    }

    func upsertPocket(_ pocket: Pocket) {
        let now = Date().timeIntervalSince1970
        if let idx = document.plan.pockets.firstIndex(where: { $0.id == pocket.id }) {
            document.plan.pockets[idx] = pocket
        } else {
            document.plan.pockets.append(pocket)
        }
        document.plan.revisions["pocket:\(pocket.id)"] = now
        document.deletedIds.removeValue(forKey: pocket.id)
        scheduleSave()
    }

    @discardableResult
    func recordPocketPayment(pocketId: String, cents: Int64) -> Bool {
        guard cents != 0, let idx = document.plan.pockets.firstIndex(where: { $0.id == pocketId }) else { return false }
        let pocket = document.plan.pockets[idx]
        if cents > 0, let account = pocket.accountID {
            let free = document.pocketCapacity(account: account, today: today)
            guard free >= cents else {
                showToast("可分罐余额仅剩 " + cash(max(0, free)), isError: true)
                return false
            }
        }
        let todaySum = pocket.balanceCents(asOf: today)
        let totalSum = pocket.entries.reduce(Int64(0)) { $0 + $1.cents }
        if cents < 0 && (todaySum + cents < 0 || totalSum + cents < 0) {
            let maxWithdrawable = max(Int64(0), min(todaySum, totalSum))
            showToast("截至今日仅可取出 \(MoneyMath.format(MoneyMath.fromCents(maxWithdrawable), hidden: hideAmounts))", isError: true)
            return false
        }
        let payment = GoalPayment(date: today, cents: cents)
        document.plan.pockets[idx].entries.append(payment)
        document.plan.revisions["pocket:\(pocketId)"] = Date().timeIntervalSince1970
        scheduleSave()
        return true
    }

    func deletePocket(id: String) {
        let now = Date().timeIntervalSince1970
        document.plan.pockets.removeAll { $0.id == id }
        document.deletedIds[id] = now
        scheduleSave()
    }

    func upsertDistribution(_ dist: Distribution) {
        let now = Date().timeIntervalSince1970
        if let idx = document.plan.distributions.firstIndex(where: { $0.id == dist.id }) {
            document.plan.distributions[idx] = dist
        } else {
            document.plan.distributions.append(dist)
        }
        document.plan.revisions["dist:\(dist.id)"] = now
        document.deletedIds.removeValue(forKey: dist.id)
        scheduleSave()
    }

    func deleteDistributions(at offsets: IndexSet) {
        let now = Date().timeIntervalSince1970
        for i in offsets where document.plan.distributions.indices.contains(i) {
            document.deletedIds[document.plan.distributions[i].id] = now
        }
        document.plan.distributions.remove(atOffsets: offsets)
        scheduleSave()
    }

    public func storageMetrics() async -> LedgerStorageMetrics {
        await store.storageMetrics(for: document)
    }

    public func loadInitialData() async {
        guard !dirty, !writing else { return }
        isLoaded = false
        do {
            let mod = await store.ledgerModificationDate()
            let diskLoaded = try await store.load()
            var loaded = diskLoaded
            let syncedPending = loaded.syncPendingRecurringStates(asOf: today)
            document = loaded
            baseline = diskLoaded
            lastKnownDiskModDate = mod
            loadError = nil
            isLoaded = true
            saveStatusText = "已就绪"
            saveBannerState = .idle
            if syncedPending {
                scheduleSave()
            } else {
                recalculate()
            }
        } catch {
            loadError = error.localizedDescription
            isLoaded = false
        }
    }
    public func displayName(forBookId id: String) -> String {
        let raw = (bookNames[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty { return raw }
        return id.isEmpty ? "主账本" : "未命名账本"
    }

    public func activeBookIds() -> [String] {
        [""] + bookNames.keys.filter { !$0.isEmpty && UUID(uuidString: $0) != nil }.sorted()
    }

    public func hasDuplicateBookName(_ candidate: String, excludingBookId: String? = nil) -> Bool {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        for id in activeBookIds() where id != excludingBookId {
            if displayName(forBookId: id).caseInsensitiveCompare(trimmed) == .orderedSame {
                return true
            }
        }
        return false
    }

    public func bookSummary(for id: String, deleted: Bool = false) -> BookSummary {
        if !deleted && id == bookID && isLoaded {
            let disk = BookDirectoryManager.inspectBook(id: id, name: displayName(forBookId: id), in: booksRootDirectory, deleted: false)
            return BookSummary(
                id: id,
                name: displayName(forBookId: id),
                transactionCount: document.transactions.count,
                accountCount: document.accounts.count,
                backupCount: disk.backupCount,
                quarantineCount: disk.quarantineCount,
                hasLedgerFile: disk.hasLedgerFile
            )
        }
        let name = deleted ? (deletedBooks.first(where: { $0.id == id })?.name ?? "已删除账本") : displayName(forBookId: id)
        return BookDirectoryManager.inspectBook(id: id, name: name, in: booksRootDirectory, deleted: deleted)
    }

    private func makeStore(forBookId id: String) -> LedgerStore {
        let dir = BookDirectoryManager.storeDirectory(forBookId: id, in: booksRootDirectory, defaults: userDefaults)
        return LedgerStore(baseDirectory: dir)
    }

    @discardableResult
    public func renameBook(id: String, to newName: String) -> Bool {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast("账本名称不能为空", isError: true)
            return false
        }
        guard id.isEmpty || bookNames[id] != nil else {
            showToast("未找到可重命名的账本", isError: true)
            return false
        }
        guard !hasDuplicateBookName(trimmed, excludingBookId: id) else {
            showToast("已存在同名账本「\(trimmed)」，请换一个名称", isError: true)
            return false
        }
        bookNames[id] = trimmed
        userDefaults.set(bookNames, forKey: BookDirectoryManager.bookNamesKey)
        Haptics.success()
        showToast("已重命名为「\(trimmed)」")
        return true
    }

    @discardableResult
    func createAndSwitchBook(name: String) async -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast("账本名称不能为空", isError: true)
            return nil
        }
        guard !hasDuplicateBookName(trimmed) else {
            showToast("已存在同名账本「\(trimmed)」，请换一个名称", isError: true)
            return nil
        }
        let newId = UUID().uuidString
        let ok = await switchBook(newId, name: trimmed)
        return ok ? newId : nil
    }

    @discardableResult
    func switchBook(_ rawId: String, name: String? = nil) async -> Bool {
        guard !replacing else { return false }
        let id: String
        if rawId.isEmpty {
            id = ""
        } else if let uuid = UUID(uuidString: rawId.trimmingCharacters(in: .whitespacesAndNewlines)) {
            id = uuid.uuidString
        } else {
            showToast("无效的账本标识", isError: true)
            return false
        }
        if !id.isEmpty && deletedBooks.contains(where: { (UUID(uuidString: $0.id)?.uuidString ?? $0.id) == id }) {
            showToast("该账本已移入最近删除，请先恢复后再切换", isError: true)
            return false
        }
        if let name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                showToast("账本名称不能为空", isError: true)
                return false
            }
            guard !hasDuplicateBookName(trimmed, excludingBookId: id) else {
                showToast("已存在同名账本「\(trimmed)」，请换一个名称", isError: true)
                return false
            }
        }
        replacing = true
        defer { replacing = false }
        lanSyncStopNonce += 1
        await flushPendingSave()
        guard !dirty else {
            showToast("当前账本尚未保存成功，已中止切换以防数据丢失", isError: true)
            return false
        }
        let targetStore = makeStore(forBookId: id)
        let targetMod = await targetStore.ledgerModificationDate()
        let diskLoaded: LedgerDocument
        do {
            diskLoaded = try await targetStore.load()
        } catch {
            showToast("目标账本载入失败，已保留当前账本：\(error.localizedDescription)", isError: true)
            return false
        }
        // Clear old book's notifications BEFORE atomically swapping bookID/store/document/baseline (no await mid-swap).
        planTask?.cancel()
        saveTask?.cancel()
        saveTask = nil
        await reminderCoordinator.clearAll(client: notificationClient)

        if let name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            bookNames[id] = trimmed
            userDefaults.set(bookNames, forKey: BookDirectoryManager.bookNamesKey)
        }
        userDefaults.set(id, forKey: BookDirectoryManager.bookKey)
        bookID = id
        store = targetStore
        activeSheet = nil
        pendingImport = nil
        undoSnapshot = nil
        toast = nil
        planResult = nil
        revision += 1
        notificationStatus = .disabledInApp
        selectedTab = .home
        ledgerFilter = LedgerFilter(year: selectedYear, month: selectedMonth)
        var loaded = diskLoaded
        let syncedPending = loaded.syncPendingRecurringStates(asOf: today)
        document = loaded
        baseline = diskLoaded
        lastKnownDiskModDate = targetMod
        loadError = nil
        isLoaded = true
        saveStatusText = "已就绪"
        saveBannerState = .idle
        if syncedPending {
            scheduleSave()
        } else {
            recalculate()
        }
        showToast("已切换至「\(currentName)」（通知仅对当前账本安排）")
        return true
    }

    /// Moves a registered sub-book into Recently Deleted (never deletes main book or invalid paths).
    /// When removing the active sub-book: flushes pending save AND verifies main book loads cleanly BEFORE switching or moving directory.
    @discardableResult
    public func softDeleteBook(id: String) async -> Bool {
        guard !replacing else { return false }
        let registeredSubIds = Set(bookNames.keys.filter { !$0.isEmpty })
        let uuid: UUID
        do {
            uuid = try BookDirectoryManager.validatedSubBookUUID(id, registeredIds: registeredSubIds)
        } catch {
            showToast(error.localizedDescription, isError: true)
            return false
        }
        let matchingKeys = bookNames.keys.filter { !$0.isEmpty && (UUID(uuidString: $0)?.uuidString ?? $0) == uuid.uuidString }
        let canonicalId = matchingKeys.first ?? uuid.uuidString
        let targetName = displayName(forBookId: canonicalId)
        let currentCanonical = UUID(uuidString: bookID)?.uuidString ?? bookID
        let isDeletingCurrent = (currentCanonical == uuid.uuidString)

        replacing = true
        defer { replacing = false }

        var preloadedMain: (doc: LedgerDocument, mod: Date?, store: LedgerStore)? = nil
        if isDeletingCurrent {
            lanSyncStopNonce += 1
            pendingImport = nil
            await flushPendingSave()
            guard !dirty else {
                showToast("当前副账本仍有未保存修改且保存失败，已中止删除并保留原账本", isError: true)
                return false
            }
            let mainStore = makeStore(forBookId: "")
            let mainMod = await mainStore.ledgerModificationDate()
            do {
                let mainDoc = try await mainStore.load()
                preloadedMain = (mainDoc, mainMod, mainStore)
            } catch {
                showToast("主账本载入失败，已中止删除并保留当前账本：\(error.localizedDescription)", isError: true)
                return false
            }
        }

        let summary = bookSummary(for: canonicalId, deleted: false)
        let record = DeletedBookRecord(
            id: uuid.uuidString,
            name: targetName,
            deletedAt: Date().timeIntervalSince1970,
            transactionCount: summary.transactionCount,
            accountCount: summary.accountCount,
            backupCount: summary.backupCount,
            quarantineCount: summary.quarantineCount
        )

        let prevBookNames = bookNames
        let prevDeleted = deletedBooks
        let prevBookKey = userDefaults.string(forKey: BookDirectoryManager.bookKey) ?? ""
        do {
            var nextNames = bookNames
            for k in matchingKeys { nextNames.removeValue(forKey: k) }
            nextNames.removeValue(forKey: uuid.uuidString)
            var nextDeleted = deletedBooks
            nextDeleted.removeAll { (UUID(uuidString: $0.id)?.uuidString ?? $0.id) == uuid.uuidString }
            nextDeleted.insert(record, at: 0)
            // Persist deleted marker & active bookKey BEFORE moving directory so concurrent Shortcuts cannot recreate a ghost directory.
            try BookDirectoryManager.saveDeletedBooks(nextDeleted, to: userDefaults)
            userDefaults.set(nextNames, forKey: BookDirectoryManager.bookNamesKey)
            if isDeletingCurrent {
                userDefaults.set("", forKey: BookDirectoryManager.bookKey)
            }
            try BookDirectoryManager.moveSubBookToDeleted(uuid: uuid, in: booksRootDirectory)
            bookNames = nextNames
            deletedBooks = nextDeleted
        } catch {
            // Directory move is the last throwing step; if it failed, only roll back UserDefaults registry.
            bookNames = prevBookNames
            deletedBooks = prevDeleted
            userDefaults.set(prevBookNames, forKey: BookDirectoryManager.bookNamesKey)
            userDefaults.set(prevBookKey, forKey: BookDirectoryManager.bookKey)
            try? BookDirectoryManager.saveDeletedBooks(prevDeleted, to: userDefaults)
            showToast("移入最近删除失败，原账本已保留：\(error.localizedDescription)", isError: true)
            return false
        }

        if let main = preloadedMain {
            planTask?.cancel()
            saveTask?.cancel()
            saveTask = nil
            await reminderCoordinator.clearAll(client: notificationClient)
            // Atomically swap bookID/store/document/baseline/ledgerFilter together with no await in between.
            bookID = ""
            store = main.store
            pendingImport = nil
            undoSnapshot = nil
            planResult = nil
            revision += 1
            notificationStatus = .disabledInApp
            ledgerFilter = LedgerFilter(year: selectedYear, month: selectedMonth)
            var loaded = main.doc
            let syncedPending = loaded.syncPendingRecurringStates(asOf: today)
            document = loaded
            baseline = main.doc
            lastKnownDiskModDate = main.mod
            loadError = nil
            isLoaded = true
            saveStatusText = "已就绪"
            saveBannerState = .idle
            if syncedPending {
                scheduleSave()
            } else {
                recalculate()
            }
            showToast("已将「\(targetName)」移入最近删除，并切回「\(currentName)」")
        } else {
            showToast("已将副账本「\(targetName)」移入最近删除（可随时恢复）")
        }
        Haptics.warning()
        return true
    }

    @discardableResult
    public func restoreDeletedBook(id: String) -> Bool {
        guard !replacing else { return false }
        let deletedIds = Set(deletedBooks.map(\.id))
        let uuid: UUID
        do {
            uuid = try BookDirectoryManager.validatedSubBookUUID(id, registeredIds: deletedIds)
        } catch {
            showToast(error.localizedDescription, isError: true)
            return false
        }
        guard let record = deletedBooks.first(where: { (UUID(uuidString: $0.id)?.uuidString ?? $0.id) == uuid.uuidString }) else {
            showToast("未找到该最近删除账本", isError: true)
            return false
        }
        var restoredName = record.name
        if hasDuplicateBookName(restoredName) {
            restoredName = "\(record.name)（已恢复）"
            var suffix = 2
            while hasDuplicateBookName(restoredName) {
                restoredName = "\(record.name)（已恢复\(suffix)）"
                suffix += 1
            }
        }
        let prevNames = bookNames
        let prevDeleted = deletedBooks
        var didMoveDirectory = false
        do {
            try BookDirectoryManager.restoreSubBookFromDeleted(uuid: uuid, in: booksRootDirectory)
            didMoveDirectory = true
            var nextNames = bookNames
            nextNames[uuid.uuidString] = restoredName
            var nextDeleted = deletedBooks
            nextDeleted.removeAll { (UUID(uuidString: $0.id)?.uuidString ?? $0.id) == uuid.uuidString }
            try BookDirectoryManager.saveDeletedBooks(nextDeleted, to: userDefaults)
            userDefaults.set(nextNames, forKey: BookDirectoryManager.bookNamesKey)
            bookNames = nextNames
            deletedBooks = nextDeleted
            Haptics.success()
            showToast("已恢复账本「\(restoredName)」")
            return true
        } catch {
            if didMoveDirectory {
                try? BookDirectoryManager.moveSubBookToDeleted(uuid: uuid, in: booksRootDirectory)
            }
            bookNames = prevNames
            deletedBooks = prevDeleted
            userDefaults.set(prevNames, forKey: BookDirectoryManager.bookNamesKey)
            try? BookDirectoryManager.saveDeletedBooks(prevDeleted, to: userDefaults)
            showToast("恢复账本失败：\(error.localizedDescription)", isError: true)
            return false
        }
    }

    @discardableResult
    public func permanentlyDeleteBook(id: String) -> Bool {
        guard !replacing else { return false }
        let deletedIds = Set(deletedBooks.map(\.id))
        let uuid: UUID
        do {
            uuid = try BookDirectoryManager.validatedSubBookUUID(id, registeredIds: deletedIds)
        } catch {
            showToast("仅允许在最近删除中永久移除副账本", isError: true)
            return false
        }
        let name = deletedBooks.first(where: { (UUID(uuidString: $0.id)?.uuidString ?? $0.id) == uuid.uuidString })?.name ?? "副账本"
        do {
            try BookDirectoryManager.permanentlyRemoveDeletedSubBook(uuid: uuid, in: booksRootDirectory)
            var nextDeleted = deletedBooks
            nextDeleted.removeAll { (UUID(uuidString: $0.id)?.uuidString ?? $0.id) == uuid.uuidString }
            try BookDirectoryManager.saveDeletedBooks(nextDeleted, to: userDefaults)
            deletedBooks = nextDeleted
            Haptics.warning()
            showToast("已永久删除「\(name)」及其本地快照")
            return true
        } catch {
            showToast("永久删除失败：\(error.localizedDescription)", isError: true)
            return false
        }
    }

    public func exportDeletedBookJSONData(id: String) throws -> Data {
        let deletedIds = Set(deletedBooks.map(\.id))
        let uuid = try BookDirectoryManager.validatedSubBookUUID(id, registeredIds: deletedIds)
        return try BookDirectoryManager.exportJSONData(forDeletedUUID: uuid, in: booksRootDirectory)
    }

    public func handleSystemDayChange(now: Date = Date()) {
        guard !isClockPinned, !replacing else { return }
        let newToday = LedgerDate.todayISO(now: now)
        guard newToday != today else { return }
        let oldToday = today
        let oldYear = LedgerDate.year(of: oldToday)
        let oldMonth = LedgerDate.month(of: oldToday)
        let newYear = LedgerDate.year(of: newToday)
        let newMonth = LedgerDate.month(of: newToday)
        today = newToday
        let monthAdvanced = (newYear != oldYear || newMonth != oldMonth)
        // Advance selected period only if the user was viewing the previous current month; preserve intentionally selected historical months.
        if selectedYear == oldYear && selectedMonth == oldMonth {
            selectedYear = newYear
            selectedMonth = newMonth
            syncPeriodToFilter()
        }
        // Keep drill-down throughDate from going stale across midnight or month-end (C2-1).
        if ledgerFilter.fromDate == nil && ledgerFilter.throughDate == oldToday {
            ledgerFilter.throughDate = monthAdvanced ? nil : newToday
        }
        if document.syncPendingRecurringStates(asOf: newToday) {
            scheduleSave()
        } else {
            recalculate()
        }
    }

    public func reloadIfExternallyModified() async {
        handleSystemDayChange()
        guard isLoaded, !dirty, !writing, !replacing else { return }
        let mod = await store.ledgerModificationDate()
        guard mod != lastKnownDiskModDate, !dirty, mod != nil else { return }
        let token = revision
        do {
            let disk = try await store.load()
            guard !dirty, !replacing, token == revision else { return }
            var loaded = disk
            let syncedPending = loaded.syncPendingRecurringStates(asOf: today)
            document = loaded
            baseline = disk
            undoSnapshot = nil
            lastKnownDiskModDate = mod
            if syncedPending {
                scheduleSave()
            } else {
                recalculate()
            }
        } catch { loadError = error.localizedDescription; isLoaded = false }
    }

    public func flushPendingSave() async {
        guard isLoaded, loadError == nil else { return }
        saveTask?.cancel()
        saveTask = nil
        while writing {
            do { try await Task.sleep(for: .milliseconds(15)) } catch { return }
        }
        guard dirty else { return }
        writing = true
        defer { writing = false }
        while dirty {
            let snapshot = document
            do {
                let saved = try await store.commit(snapshot, baseline: baseline)
                baseline = saved
                if saved != snapshot {
                    if document == snapshot { document = saved }
                    else { document.absorbAppends(saved, since: snapshot) }
                    undoSnapshot?.absorbAppends(saved, since: snapshot)
                    recalculate()
                }
                dirty = document != saved
                lastKnownDiskModDate = await store.ledgerModificationDate()
                saveStatusText = dirty ? "保存中…" : "已保存"
                saveBannerState = dirty ? .saving : .saved
            } catch {
                saveStatusText = "未保存，请重试"
                saveBannerState = .failed(error.localizedDescription)
                showToast("保存失败：" + error.localizedDescription, isError: true)
                return
            }
        }
    }

    private func scheduleSave() {
        guard isLoaded, loadError == nil else { return }
        dirty = true
        saveStatusText = "保存中…"
        saveBannerState = .saving
        recalculate()
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            guard let self else { return }
            self.saveTask = nil
            await self.flushPendingSave()
        }
    }

    func exportRecovery() async throws -> URL {
        let url = await store.ledgerFileURL()
        let data = dirty ? try await store.encodeDocument(document) : try Data(contentsOf: url)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("恢复副本-\(UUID().uuidString).json")
        try data.write(to: copy, options: [.atomic,.completeFileProtection])
        return copy
    }

    func backupAndReload() async {
        guard dirty, !writing, !replacing, isLoaded else { return }
        replacing = true
        defer { replacing = false }
        saveTask?.cancel()
        saveTask = nil
        let start = revision
        let pending = document
        do {
            let disk = try await store.load()
            _ = try await store.createBackup(reason: "未保存修改", document: pending)
            guard start == revision, !writing else {
                showToast("期间有新修改，请重试", isError: true)
                return
            }
            document = disk
            baseline = disk
            dirty = false
            lastKnownDiskModDate = await store.ledgerModificationDate()
            pendingImport = nil
            undoSnapshot = nil
            saveStatusText = "已重新载入"
            saveBannerState = .idle
            recalculate()
            showToast("未保存的内容已放入历史快照")
        } catch {
            showToast("保留当前修改：" + error.localizedDescription, isError: true)
        }
    }

    private func replaceBook(_ target: LedgerDocument, reason: String) async throws {
        guard !replacing else { throw LedgerStoreError.invalidDocument("正在处理其他任务") }
        replacing = true
        defer { replacing = false }
        await flushPendingSave()
        guard !dirty else { throw LedgerStoreError.invalidDocument("请先解决未保存的修改") }
        var saved = target
        if !isLoaded {
            try await store.repair(target)
        } else {
            saved = try await store.commit(target, baseline: baseline, reason: reason)
        }
        baseline = saved
        document = saved
        isLoaded = true
        loadError = nil
        lastKnownDiskModDate = await store.ledgerModificationDate()
        undoSnapshot = nil
        saveStatusText = "已保存"
        saveBannerState = .saved
        recalculate()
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
        let previous = document.transactions.first { $0.id == tx.id }
        guard tx.amount > 0, document.validAccounts(tx.accountId, tx.toAccountId, tx.type, preserving: previous) else {
            showToast("请检查金额及账户", isError: true); return
        }
        if let previous, (previous.amount != tx.amount || previous.accountId != tx.accountId ||
           previous.date != tx.date || previous.category != tx.category || !tx.canDistribute(on: today)),
           previous.type == .income, protectSplit([tx.id]) { return }
        var row = tx
        if let previous, let payKey = previous.paymentKey,
           let boundLoan = document.plan.loans.first(where: { payKey.hasPrefix($0.id + "-") }) {
            let isPayoffTx = payKey == "\(boundLoan.id)-payoff" && boundLoan.payoff != nil
            if isPayoffTx {
                if previous.amount != row.amount || row.type != .expense || previous.accountId != row.accountId
                    || previous.date != row.date || !row.include || row.balanceOnly == true || row.isPing
                    || row.isPendingPlanned == true || row.date > today {
                    showToast("该流水关联了贷款「\(boundLoan.name)」提前结清，请先在贷款页撤销结清后再修改状态、日期、分类、金额或账户", isError: true)
                    return
                }
            } else if previous.amount != row.amount || row.type != .expense || previous.accountId != row.accountId || row.balanceOnly == true || row.isPing {
                showToast("贷款还款金额、类型、扣款账户与统计口径受还款计划保护，请先解除关联后再修改", isError: true)
                return
            }
        }
        if let original = row.refundForTxId {
            guard let source = document.transactions.first(where: { $0.id == original && $0.type == .expense }),
                  row.type == .income else {
                showToast("原消费记录不存在或类型不匹配", isError: true); return
            }
            row.offsetExpenseCategory = source.category
        }
        var candidate = document.transactions
        if let idx = candidate.firstIndex(where: { $0.id == row.id }) {
            candidate[idx] = row
        } else {
            candidate.append(row)
        }
        if let previous, previous.type == .expense {
            for i in candidate.indices where candidate[i].refundForTxId == previous.id {
                candidate[i].offsetExpenseCategory = row.category
            }
        }
        if let conflictMsg = document.validateRefundInvariants(for: candidate) {
            showToast(conflictMsg, isError: true); return
        }
        if let recurringConflict = document.recurringSettlementConflict(for: row, asOf: today) {
            showToast(recurringConflict, isError: true); return
        }
        if let loanConflict = document.loanPaymentConflict(for: row, asOf: today, in: candidate) {
            showToast(loanConflict, isError: true); return
        }
        let nowTs = Date().timeIntervalSince1970
        if let previous, previous.type == .expense {
            for i in document.transactions.indices where document.transactions[i].refundForTxId == previous.id {
                document.transactions[i].offsetExpenseCategory = row.category
                document.transactions[i].updatedAt = nowTs
            }
        }
        row.updatedAt = nowTs
        if row.createdAt == nil { row.createdAt = row.updatedAt }

        // Auto-ensure category exists in document unless archived.
        switch row.type {
        case .income:
            if !row.category.isEmpty && !document.plan.archivedIncomes.contains(row.category) && !document.incomeCategories.contains(row.category) {
                document.incomeCategories.append(row.category)
            }
        case .expense:
            if !row.category.isEmpty && !document.plan.archivedExpenses.contains(row.category) && !document.expenseCategories.contains(where: { $0.name == row.category }) {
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

        document.reconcileOffsets([row.refundForTxId ?? row.id])
        if let reopened = document.syncRecurringState(for: row, asOf: today, nowTs: nowTs) {
            deletedFixedBillNotice = DeletedFixedBillNotice(ruleId: reopened.ruleId, ruleTitle: reopened.ruleTitle, month: reopened.month, isDeleted: false)
        }
        document.deletedIds.removeValue(forKey: row.id)
        document.plan.trash.removeAll { $0.id==row.id }
        lastUsedAccountId = row.accountId
        lastUsedTypeRaw = row.type.rawValue
        scheduleSave()
        Haptics.success()

        let txYear = LedgerDate.year(of: row.date)
        let txMonth = LedgerDate.month(of: row.date)
        let outsidePeriod = !LedgerCalculator.inPeriod(iso: row.date, year: selectedYear, month: selectedMonth)
        if !isEdit && outsidePeriod && txYear > 0 && txMonth > 0 {
            showToast("已记入 \(String(txYear))年\(txMonth)月 \(MoneyMath.format(row.amount, hidden: hideAmounts))", jumpToYear: txYear, jumpToMonth: txMonth)
        } else {
            showToast(isEdit ? "已更新流水" : "已记下 \(MoneyMath.format(row.amount, hidden: hideAmounts))")
        }
    }

    private func reopenRecurringPeriods(forRemoved removed: [Transaction]) -> DeletedFixedBillNotice? {
        let nowTs = Date().timeIntervalSince1970
        var lastNotice: DeletedFixedBillNotice?
        for tx in removed {
            let ym = tx.fixedPeriodMonth
            for idx in document.recurringRules.indices {
                let rule = document.recurringRules[idx]
                let matchesByField = tx.fixedRule == rule.id
                let matchedStateMonth = rule.periodStates?.first(where: { $0.value.txId == tx.id })?.key
                guard matchesByField || matchedStateMonth != nil else { continue }
                let targetYM = matchedStateMonth ?? ym
                // Only reopen if this exact period is currently `.confirmed` AND tied to `tx` (never clobber `.skipped` or another confirmed tx2).
                guard rule.periodStatus(for: targetYM) == .confirmed else { continue }
                let confirmedTxId = rule.periodStates?[targetYM]?.txId
                let otherEffectiveExists = document.transactions.contains { other in
                    other.fixedRule == rule.id && other.fixedPeriodMonth == targetYM
                        && document.isEffectiveRecurringSettlement(other, for: rule, asOf: today)
                }
                guard confirmedTxId == tx.id || (confirmedTxId == nil && !otherEffectiveExists) else { continue }
                var map = document.seededPeriodStates(forRuleAt: idx, excluding: targetYM)
                map[targetYM] = RecurringPeriodRecord(status: .pending, txId: nil, updatedAt: nowTs)
                document.recurringRules[idx].periodStates = map
                if document.recurringRules[idx].lastHandledMonth == targetYM {
                    document.recurringRules[idx].lastHandledMonth = nil
                }
                document.recurringRules[idx].recomputeLastHandledMonth()
                document.plan.revisions[rule.id] = nowTs
                lastNotice = DeletedFixedBillNotice(ruleId: rule.id, ruleTitle: rule.title, month: targetYM, isDeleted: true)
            }
        }
        return lastNotice
    }

    public func deleteTransaction(id: String) {
        if protectSplit([id]) { return }
        guard let idx = document.transactions.firstIndex(where: { $0.id == id }) else { return }
        guard !document.transactions.contains(where: { $0.refundForTxId == id }) else { showToast("请先删除关联回款", isError: true); return }
        undoSnapshot = document
        var removed = document.transactions.remove(at: idx)
        let reopenedLoanPayoff = clearLoanPayoffs(forRemoved: [removed])
        if reopenedLoanPayoff != nil || removed.paymentKey?.hasSuffix("-payoff") == true {
            removed.paymentKey = nil
            if let origCat = removed.originalCategoryBeforeLoanLink, !origCat.isEmpty {
                removed.category = origCat
                removed.originalCategoryBeforeLoanLink = nil
            }
        }
        document.plan.trash.append(TrashItem(row: removed, removed: Date().timeIntervalSince1970))
        if let linked = removed.refundForTxId { document.reconcileOffsets([linked]) }
        document.deletedIds[id] = Date().timeIntervalSince1970
        if let notice = reopenRecurringPeriods(forRemoved: [removed]) {
            deletedFixedBillNotice = notice
        }
        scheduleSave()
        Haptics.warning()
        if let loanName = reopenedLoanPayoff {
            showToast("已删除结清流水，贷款「\(loanName)」已恢复待还与后续预留", canUndo: true)
        } else {
            showToast("已删除「\(removed.category)」", canUndo: true)
        }
    }

    public func toggleTransactionInclude(id: String) {
        if protectSplit([id]) { return }
        guard let idx = document.transactions.firstIndex(where: { $0.id == id }) else { return }
        if document.transactions[idx].include, let loanName = activePayoffLoanName(for: document.transactions[idx]) {
            showToast("该流水关联了贷款「\(loanName)」的提前结清，请前往「资产 → 贷款」撤销提前结清", isError: true)
            return
        }
        var candidate = document.transactions
        candidate[idx].include.toggle()
        candidate[idx].balanceOnly = nil
        if let conflictMsg = document.validateRefundInvariants(for: candidate) {
            showToast(conflictMsg, isError: true)
            return
        }
        if let recurringConflict = document.recurringSettlementConflict(for: candidate[idx], asOf: today) {
            showToast(recurringConflict, isError: true)
            return
        }
        if let loanConflict = document.loanPaymentConflict(for: candidate[idx], asOf: today, in: candidate) {
            showToast(loanConflict, isError: true)
            return
        }
        undoSnapshot = document
        let nowTs = Date().timeIntervalSince1970
        document.transactions[idx].include.toggle()
        document.transactions[idx].balanceOnly = nil
        document.transactions[idx].updatedAt = nowTs
        let updatedTx = document.transactions[idx]
        if let linked = updatedTx.refundForTxId { document.reconcileOffsets([linked]) }
        let reopened = document.syncRecurringState(for: updatedTx, asOf: today, nowTs: nowTs)
        let included = updatedTx.include
        scheduleSave()
        Haptics.selection()
        if reopened != nil {
            showToast("已改为不计入并恢复该期账单预留", canUndo: true)
        } else {
            showToast(included ? "已改为计入汇总" : "已改为不计入汇总", canUndo: true)
        }
    }

    public func confirmPlannedTransaction(id: String, enableInclude: Bool = false) {
        guard let idx = document.transactions.firstIndex(where: { $0.id == id }) else { return }
        guard document.transactions[idx].isPendingPlanned == true else { return }
        if !document.transactions[idx].include && !enableInclude {
            showToast("该笔计划流水当前为「仅备忘」，请先设为计入后再确认生效", isError: true)
            return
        }
        var candidate = document.transactions
        candidate[idx].isPendingPlanned = nil
        if enableInclude {
            candidate[idx].include = true
        }
        if candidate[idx].date > today {
            candidate[idx].date = today
        }
        if let conflictMsg = document.validateRefundInvariants(for: candidate) {
            showToast(conflictMsg, isError: true)
            return
        }
        if let recurringConflict = document.recurringSettlementConflict(for: candidate[idx], asOf: today) {
            showToast(recurringConflict, isError: true)
            return
        }
        if let loanConflict = document.loanPaymentConflict(for: candidate[idx], asOf: today, in: candidate) {
            showToast(loanConflict, isError: true)
            return
        }
        undoSnapshot = document
        let nowTs = Date().timeIntervalSince1970
        document.transactions[idx] = candidate[idx]
        document.transactions[idx].updatedAt = nowTs
        let confirmed = document.transactions[idx]
        document.reconcileOffsets([confirmed.refundForTxId ?? id])
        _ = document.syncRecurringState(for: confirmed, asOf: today, nowTs: nowTs)
        scheduleSave()
        Haptics.success()
        let verb: String
        switch confirmed.type {
        case .income: verb = "已确认到账并计入实际余额"
        case .expense: verb = "已确认扣款并计入实际余额"
        case .transfer: verb = "已确认划转并计入实际余额"
        }
        showToast(verb, canUndo: true)
    }

    public func duplicateTransaction(_ tx: Transaction) {
        var copy = tx
        copy.id = "tx-" + UUID().uuidString.lowercased()
        copy.date = today
        copy.createdAt = Date().timeIntervalSince1970
        copy.updatedAt = copy.createdAt
        copy.reimbursedAmount = nil
        copy.refundForTxId = nil
        copy.offsetExpenseCategory = nil
        copy.paymentKey = nil
        copy.fixedRule = nil
        copy.receipt = nil
        copy.sourceAllocation = nil
        copy.isPendingPlanned = nil
        if copy.reimburseStatus == .reimbursed { copy.reimburseStatus = nil }
        upsertTransaction(copy)
    }

    // MARK: - C5 Reimbursement & Refund Actions

    public func togglePendingReimburse(id: String) {
        guard let idx = document.transactions.firstIndex(where: { $0.id == id }),
              document.transactions[idx].type == .expense else { return }
        let tx = document.transactions[idx]
        let isNowPending = tx.reimburseStatus != .pending
        if isNowPending {
            guard tx.include, tx.balanceOnly != true, tx.isPendingPlanned != true,
                  document.settledCents(id) < MoneyMath.toCents(tx.amount) else {
                showToast("该笔支出已全额报销或未计入统计，无法标为待报销", isError: true)
                return
            }
        }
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
        let original = document.transactions[idx]
        guard safeAmount > 0,
              document.validAccounts(accountId, nil, .income),
              original.include,
              original.balanceOnly != true,
              original.isPendingPlanned != true else {
            showToast("原支出未计入汇总或账户不可用", isError: true); return
        }
        let now = Date().timeIntervalSince1970
        let catName = "报销入账"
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
        if let conflictMsg = document.validateRefundInvariants(for: document.transactions + [inflow]) {
            showToast(conflictMsg, isError: true); return
        }
        undoSnapshot = document
        document.transactions[idx].reimburseStatus = .reimbursed
        document.transactions[idx].reimbursedAmount = MoneyMath.round2((original.reimbursedAmount ?? 0) + safeAmount)
        document.transactions[idx].updatedAt = now
        if !document.incomeCategories.contains(catName) {
            document.incomeCategories.append(catName)
        }
        document.transactions.append(inflow)
        document.reconcileOffsets([originalTxId])
        scheduleSave()
        Haptics.success()
        showToast("已报销入账 \(MoneyMath.format(safeAmount, hidden: hideAmounts))，已冲抵「\(original.category)」", canUndo: true)
    }

    public func recordRefund(originalTxId: String, amount: Double, accountId: String, dateISO: String, note: String) {
        guard let idx = document.transactions.firstIndex(where: { $0.id == originalTxId }),
              document.transactions[idx].type == .expense else { return }
        let safeAmount = MoneyMath.round2(amount)
        let original = document.transactions[idx]
        guard safeAmount > 0,
              document.validAccounts(accountId, nil, .income),
              original.include,
              original.balanceOnly != true,
              original.isPendingPlanned != true else {
            showToast("原支出未计入汇总或账户不可用", isError: true); return
        }
        let now = Date().timeIntervalSince1970
        let catName = "退款"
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
        if let conflictMsg = document.validateRefundInvariants(for: document.transactions + [refundTx]) {
            showToast(conflictMsg, isError: true); return
        }
        undoSnapshot = document
        document.transactions[idx].reimbursedAmount = MoneyMath.round2((original.reimbursedAmount ?? 0) + safeAmount)
        document.transactions[idx].updatedAt = now
        if !document.incomeCategories.contains(catName) {
            document.incomeCategories.append(catName)
        }
        document.transactions.append(refundTx)
        document.reconcileOffsets([originalTxId])
        scheduleSave()
        Haptics.success()
        showToast("已记退款 \(MoneyMath.format(safeAmount, hidden: hideAmounts))，已冲抵「\(original.category)」", canUndo: true)
    }

    // MARK: - C7 Batch Transaction Operations

    @discardableResult
    public func batchDeleteTransactions(ids: Set<String>) -> Bool {
        if protectSplit(ids) { return false }
        guard !ids.isEmpty else { return false }
        let now = Date().timeIntervalSince1970
        guard !document.transactions.contains(where: { t in ids.contains(t.refundForTxId ?? "") && !ids.contains(t.id) }) else {
            showToast("请同时选择相关退款", isError: true); return false
        }
        let removed = document.transactions.filter { ids.contains($0.id) }
        guard !removed.isEmpty else { return false }
        undoSnapshot = document
        let reopenedLoanPayoff = clearLoanPayoffs(forRemoved: removed)
        let cleanedForTrash: [Transaction] = removed.map { row in
            var copy = row
            if copy.paymentKey?.hasSuffix("-payoff") == true {
                copy.paymentKey = nil
                if let origCat = copy.originalCategoryBeforeLoanLink, !origCat.isEmpty {
                    copy.category = origCat
                    copy.originalCategoryBeforeLoanLink = nil
                }
            }
            return copy
        }
        document.plan.trash += cleanedForTrash.map { TrashItem(row: $0, removed: now) }
        let removedCount = removed.count
        for row in removed { document.deletedIds[row.id] = now }
        document.transactions.removeAll { ids.contains($0.id) }
        if let notice = reopenRecurringPeriods(forRemoved: removed) {
            deletedFixedBillNotice = notice
        }
        document.reconcileOffsets(Set(removed.compactMap(\.refundForTxId)))
        scheduleSave()
        Haptics.warning()
        if let loanName = reopenedLoanPayoff {
            showToast("已批量删除 \(removedCount) 笔流水，贷款「\(loanName)」已恢复待还", canUndo: true)
        } else {
            showToast("已批量删除 \(removedCount) 笔流水", canUndo: true)
        }
        return true
    }

    @discardableResult
    public func batchUpdateCategory(ids: Set<String>, category: String, forType: TransactionType) -> Bool {
        if protectSplit(ids) { return false }
        let trimmed = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ids.isEmpty, !trimmed.isEmpty, forType != .transfer else { return false }
        let isPingTarget = (trimmed == "平账" || trimmed == "平帐")
        var skippedLoanCount = 0
        let targetIndices = document.transactions.indices.filter { i in
            let tx = document.transactions[i]
            guard ids.contains(tx.id) && tx.type == forType else { return false }
            if isPingTarget, let key = tx.paymentKey, !key.isEmpty,
               document.plan.loans.contains(where: { key.hasPrefix($0.id + "-") }) {
                skippedLoanCount += 1
                return false
            }
            return true
        }
        guard !targetIndices.isEmpty else {
            showToast(skippedLoanCount > 0
                      ? "贷款关联流水不能改为「\(trimmed)」，请先解除关联或撤销结清"
                      : "所选流水中没有可修改的\(forType.title)记录", isError: true)
            return false
        }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        let updatedIds = Set(targetIndices.map { document.transactions[$0].id })
        for i in targetIndices {
            document.transactions[i].category = trimmed
            document.transactions[i].updatedAt = now
        }
        if forType == .expense {
            for i in document.transactions.indices {
                guard let source = document.transactions[i].refundForTxId, updatedIds.contains(source) else { continue }
                document.transactions[i].offsetExpenseCategory = trimmed
                document.transactions[i].updatedAt = now
            }
        }
        scheduleSave()
        Haptics.success()
        if skippedLoanCount > 0 {
            showToast("已批量修改 \(targetIndices.count) 笔分类为「\(trimmed)」（已跳过 \(skippedLoanCount) 笔贷款关联流水）", canUndo: true)
        } else {
            showToast("已批量修改 \(targetIndices.count) 笔分类为「\(trimmed)」", canUndo: true)
        }
        return true
    }

    @discardableResult
    public func batchUpdateAccount(ids: Set<String>, accountId: String) -> Bool {
        if protectSplit(ids) { return false }
        guard !ids.isEmpty, document.activeAccounts.contains(where: { $0.id == accountId }) else { return false }
        var skippedLoanCount = 0
        let targetIndices = document.transactions.indices.filter { i in
            let tx = document.transactions[i]
            guard ids.contains(tx.id) else { return false }
            if let key = tx.paymentKey, !key.isEmpty,
               document.plan.loans.contains(where: { key.hasPrefix($0.id + "-") }) {
                skippedLoanCount += 1
                return false
            }
            return !(tx.type == .transfer && tx.toAccountId == accountId)
        }
        guard !targetIndices.isEmpty else {
            showToast(skippedLoanCount > 0
                      ? "贷款关联流水的扣款账户受还款计划保护，请先解除关联或撤销结清"
                      : "所选转账记录的转入账户已是目标账户，未作修改", isError: true)
            return false
        }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        for i in targetIndices {
            document.transactions[i].accountId = accountId
            document.transactions[i].updatedAt = now
        }
        let accName = document.account(by: accountId)?.name ?? "目标账户"
        scheduleSave()
        Haptics.success()
        if skippedLoanCount > 0 {
            showToast("已批量修改 \(targetIndices.count) 笔账户为「\(accName)」（已跳过 \(skippedLoanCount) 笔贷款关联流水）", canUndo: true)
        } else {
            showToast("已批量修改 \(targetIndices.count) 笔账户为「\(accName)」", canUndo: true)
        }
        return true
    }

    @discardableResult
    public func batchUpdateInclude(ids: Set<String>, include: Bool) -> Bool {
        if protectSplit(ids) { return false }
        guard !ids.isEmpty else { return false }
        if !include {
            for tx in document.transactions where ids.contains(tx.id) {
                if let loanName = activePayoffLoanName(for: tx) {
                    showToast("所选流水包含贷款「\(loanName)」的提前结清记录，请先在贷款页撤销结清", isError: true)
                    return false
                }
            }
        }
        var candidate = document.transactions
        var updated = 0
        for i in candidate.indices where ids.contains(candidate[i].id) {
            candidate[i].include = include
            candidate[i].balanceOnly = nil
            updated += 1
        }
        guard updated > 0 else { return false }
        if let conflictMsg = document.validateRefundInvariants(for: candidate) {
            showToast(conflictMsg, isError: true)
            return false
        }
        for i in candidate.indices where ids.contains(candidate[i].id) {
            if let recurringConflict = document.recurringSettlementConflict(for: candidate[i], asOf: today, in: candidate) {
                showToast(recurringConflict, isError: true)
                return false
            }
            if let loanConflict = document.loanPaymentConflict(for: candidate[i], asOf: today, in: candidate) {
                showToast(loanConflict, isError: true)
                return false
            }
        }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        for i in candidate.indices where ids.contains(candidate[i].id) {
            candidate[i].updatedAt = now
        }
        document.transactions = candidate
        var reopenedCount = 0
        for tx in document.transactions where ids.contains(tx.id) {
            if document.syncRecurringState(for: tx, asOf: today, nowTs: now) != nil {
                reopenedCount += 1
            }
        }
        document.reconcileOffsets(Set(document.transactions.compactMap(\.refundForTxId)))
        scheduleSave()
        Haptics.selection()
        if reopenedCount > 0 {
            showToast("已将 \(updated) 笔设为不计入并恢复 \(reopenedCount) 项账单预留", canUndo: true)
        } else {
            showToast(include ? "已将 \(updated) 笔设为计入汇总" : "已将 \(updated) 笔设为不计入汇总", canUndo: true)
        }
        return true
    }

    @discardableResult
    public func batchSetReimburseStatus(ids: Set<String>, status: ReimburseStatus?) -> Bool {
        guard !ids.isEmpty else { return false }
        let targetIndices = document.transactions.indices.filter { i in
            let tx = document.transactions[i]
            guard ids.contains(tx.id), tx.type == .expense else { return false }
            if status == .pending {
                return tx.include && tx.balanceOnly != true && tx.isPendingPlanned != true
                    && document.settledCents(tx.id) < MoneyMath.toCents(tx.amount)
            }
            return true
        }
        guard !targetIndices.isEmpty else {
            showToast(status == .pending ? "所选流水中没有可设为待报销的支出记录" : "所选流水中没有支出记录", isError: true)
            return false
        }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        for i in targetIndices {
            document.transactions[i].reimburseStatus = status
            document.transactions[i].updatedAt = now
        }
        scheduleSave()
        Haptics.selection()
        let label = status?.title ?? "普通支出"
        showToast("已将 \(targetIndices.count) 笔支出设为「\(label)」", canUndo: true)
        return true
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
            || document.plan.trash.contains { $0.row.accountId == id || $0.row.toAccountId == id }
            || document.plan.loans.contains { $0.account == id }
            || document.plan.pockets.contains { $0.accountID == id }
            || document.plan.distributions.contains { $0.to == id }
            || document.goals.contains { $0.accountId == id }
            || document.recurringRules.contains { $0.accountId == id || $0.toAccountId == id }
            || document.templates.contains { $0.accountId == id || $0.toAccountId == id }
            || document.allocations.contains { $0.fromAccountId == id || $0.toAccountId == id }
        if used {
            archiveAccount(id: id, archived: true)
            return
        }
        undoSnapshot = document
        document.accounts.removeAll { $0.id == id }
        if document.plan.accounts.contains(id) {
            document.plan.useCustomAccounts = true
            document.plan.accounts.removeAll { $0 == id }
            document.plan.revisions["plan"] = Date().timeIntervalSince1970
        }
        scheduleSave()
        Haptics.warning()
        showToast("已删除账户", canUndo: true)
    }

    // MARK: - Allocations CRUD

    @discardableResult
    public func upsertAllocation(_ allocation: Allocation) -> Bool {
        let previous = document.allocations.first { $0.id == allocation.id }
        guard document.incomeReference(for: allocation) == nil,
              previous.flatMap({ document.incomeReference(for: $0) }) == nil else {
            showToast("请从原收入调整整笔分配", isError: true)
            return false
        }
        guard allocation.amount > 0, MoneyMath.toCents(allocation.amount) > 0 else {
            showToast("分配金额需要大于零", isError: true)
            return false
        }
        if let previous, document.transactions.contains(where: { $0.sourceAllocation == allocation.id }),
           previous.fromAccountId != allocation.fromAccountId || previous.toAccountId != allocation.toAccountId ||
           previous.amount != allocation.amount {
            showToast("请先在「分配收入 → 计划与实记」解除关联", isError: true)
            return false
        }
        document.deletedIds.removeValue(forKey: allocation.id)
        document.plan.revisions[allocation.id] = Date().timeIntervalSince1970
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
        return true
    }

    @discardableResult
    public func deleteAllocation(id: String) -> Bool {
        guard let item = document.allocations.first(where: { $0.id == id }) else { return false }
        guard document.incomeReference(for: item) == nil else {
            showToast("请从原收入撤销整笔分配", isError: true)
            return false
        }
        undoSnapshot = document
        let now = Date().timeIntervalSince1970
        for i in document.transactions.indices where document.transactions[i].sourceAllocation == id {
            document.transactions[i].sourceAllocation = nil
            document.transactions[i].updatedAt = now
        }
        document.allocations.removeAll { $0.id == id }
        document.deletedIds[id] = now
        scheduleSave()
        Haptics.warning()
        showToast("已删除计划，实际流水保留", canUndo: true)
        return true
    }

    // MARK: - Goals CRUD

    public func upsertGoal(_ goal: SavingsGoal) {
        document.plan.revisions[goal.id] = Date().timeIntervalSince1970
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
        let safeBudget = budget.isFinite ? MoneyMath.round2(max(0, budget)) : 0
        let nowTs = Date().timeIntervalSince1970
        if document.plan.archivedExpenses.remove(trimmed) != nil {
            document.plan.revisions["cat:exp:add:\(trimmed)"] = nowTs
            document.plan.revisions["plan"] = nowTs
        }
        document.expenseCategories.append(ExpenseCategory(name: trimmed, budget: safeBudget))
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
        let nowTs = Date().timeIntervalSince1970
        if document.plan.archivedIncomes.remove(trimmed) != nil {
            document.plan.revisions["cat:inc:add:\(trimmed)"] = nowTs
            document.plan.revisions["plan"] = nowTs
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
        let now = Date().timeIntervalSince1970
        document.plan.archivedExpenses.remove(trimmed)
        document.plan.archivedExpenses.insert(oldName)
        document.plan.revisions["cat:exp:add:\(trimmed)"] = now
        document.plan.revisions["cat:exp:del:\(oldName)"] = now
        document.plan.revisions["plan"] = now
        if let idx = document.expenseCategories.firstIndex(where: { $0.name == oldName }) {
            document.expenseCategories[idx].name = trimmed
        }
        for i in document.templates.indices where document.templates[i].category==oldName && document.templates[i].type == .expense {
            document.templates[i].category=trimmed
            document.plan.revisions[document.templates[i].id]=now
        }
        for i in document.recurringRules.indices where document.recurringRules[i].category==oldName && document.recurringRules[i].type == .expense {
            document.recurringRules[i].category=trimmed
            document.plan.revisions[document.recurringRules[i].id]=now
        }
        for key in Array(document.plan.byCategory.keys) {
            if let value=document.plan.byCategory[key]?.removeValue(forKey:oldName) {
                document.plan.byCategory[key]?[trimmed]=value
                document.plan.revisions["budget:c:\(key):\(oldName)"] = now
                document.plan.revisions["budget:c:\(key):\(trimmed)"] = now
            }
        }
        let oldExpKey = CategoryVisuals.styleKey(category: oldName, type: .expense)
        let newExpKey = CategoryVisuals.styleKey(category: trimmed, type: .expense)
        if let style = document.categoryStyles.removeValue(forKey: oldExpKey) {
            document.categoryStyles[newExpKey] = style
        } else if let legacyStyle = document.categoryStyles[oldName] {
            document.categoryStyles[newExpKey] = legacyStyle
            if !document.incomeCategories.contains(oldName) {
                document.categoryStyles.removeValue(forKey: oldName)
            }
        }
        for i in document.transactions.indices {
            if document.transactions[i].type == .expense && document.transactions[i].category == oldName {
                document.transactions[i].category = trimmed
                document.transactions[i].updatedAt = now
            }
            if document.transactions[i].offsetExpenseCategory == oldName {
                document.transactions[i].offsetExpenseCategory = trimmed
                document.transactions[i].updatedAt = now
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
        let now = Date().timeIntervalSince1970
        document.plan.archivedIncomes.remove(trimmed)
        document.plan.archivedIncomes.insert(oldName)
        document.plan.revisions["cat:inc:add:\(trimmed)"] = now
        document.plan.revisions["cat:inc:del:\(oldName)"] = now
        document.plan.revisions["plan"] = now
        for i in document.templates.indices where document.templates[i].category==oldName && document.templates[i].type == .income {
            document.templates[i].category=trimmed
            document.plan.revisions[document.templates[i].id]=now
        }
        for i in document.recurringRules.indices where document.recurringRules[i].category==oldName && document.recurringRules[i].type == .income {
            document.recurringRules[i].category=trimmed
            document.plan.revisions[document.recurringRules[i].id]=now
        }
        if let idx = document.incomeCategories.firstIndex(of: oldName) {
            document.incomeCategories[idx] = trimmed
        }
        let oldIncKey = CategoryVisuals.styleKey(category: oldName, type: .income)
        let newIncKey = CategoryVisuals.styleKey(category: trimmed, type: .income)
        if let style = document.categoryStyles.removeValue(forKey: oldIncKey) {
            document.categoryStyles[newIncKey] = style
        } else if let legacyStyle = document.categoryStyles[oldName] {
            document.categoryStyles[newIncKey] = legacyStyle
            if !document.expenseCategories.contains(where: { $0.name == oldName }) {
                document.categoryStyles.removeValue(forKey: oldName)
            }
        }
        for i in document.transactions.indices where document.transactions[i].type == .income && document.transactions[i].category == oldName {
            document.transactions[i].category = trimmed
            document.transactions[i].updatedAt = now
        }
        for i in document.plan.distributions.indices where document.plan.distributions[i].category == oldName {
            document.plan.distributions[i].category = trimmed
            document.plan.revisions["dist:" + document.plan.distributions[i].id] = now
        }
        for i in document.allocations.indices where document.allocations[i].source == oldName {
            document.allocations[i].source = trimmed
            document.plan.revisions[document.allocations[i].id] = now
        }
        scheduleSave()
    }

    public func updateCategoryStyle(name: String, style: CategoryStyle, type: TransactionType? = nil) {
        let key = type.map { CategoryVisuals.styleKey(category: name, type: $0) } ?? name
        document.categoryStyles[key] = style
        scheduleSave()
        Haptics.selection()
    }

    public func updateCategoryBudget(name: String, budget: Double) {
        let safeBudget = budget.isFinite ? MoneyMath.round2(max(0, budget)) : 0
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
        let nowTs = Date().timeIntervalSince1970
        document.plan.archivedExpenses.insert(name)
        document.plan.revisions["cat:exp:del:\(name)"] = nowTs
        document.plan.revisions["plan"] = nowTs
        document.expenseCategories.removeAll { $0.name == name }
        scheduleSave()
        Haptics.warning()
        showToast("已删除分类「\(name)」（旧流水保留原名）", canUndo: true)
    }

    public func deleteIncomeCategory(name: String) {
        undoSnapshot = document
        let nowTs = Date().timeIntervalSince1970
        document.plan.archivedIncomes.insert(name)
        document.plan.revisions["cat:inc:del:\(name)"] = nowTs
        document.plan.revisions["plan"] = nowTs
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
        if let val = amount, val.isFinite, val > 0 {
            let rounded = MoneyMath.round2(val)
            document.settings.monthlyTotalBudget = rounded
            scheduleSave()
            Haptics.success()
            showToast("已设置月度总预算 \(MoneyMath.format(rounded, hidden: hideAmounts))")
        } else {
            document.settings.monthlyTotalBudget = nil
            scheduleSave()
            Haptics.selection()
            showToast("已恢复按各分类预算自动汇总")
        }
    }

    // MARK: - Templates & Recurring Rules

    public func upsertTemplate(_ tpl: TransactionTemplate) {
        document.plan.revisions[tpl.id] = Date().timeIntervalSince1970
        if let idx = document.templates.firstIndex(where: { $0.id == tpl.id }) {
            document.templates[idx] = tpl
        } else {
            document.templates.append(tpl)
        }
        scheduleSave()
        Haptics.success()
    }

    public func deleteTemplate(id: String) {
        document.deletedIds[id] = Date().timeIntervalSince1970
        document.templates.removeAll { $0.id == id }
        scheduleSave()
    }

    public func upsertRecurringRule(_ rule: RecurringRule) {
        var r = rule
        document.plan.revisions[r.id] = Date().timeIntervalSince1970
        if let idx = document.recurringRules.firstIndex(where: { $0.id == r.id }) {
            if r.createdMonth == nil { r.createdMonth = document.recurringRules[idx].createdMonth }
            if r.periodStates == nil { r.periodStates = document.recurringRules[idx].periodStates }
            let old = document.recurringRules[idx]
            let current = String(today.prefix(7))
            if old.enabled && !r.enabled {
                // If this month's due day passed, that bill stays pending on restart.
                let day = min(old.dayOfMonth, LedgerDate.daysInMonth(year: LedgerDate.year(of: today), month: LedgerDate.month(of: today)))
                r.pausedFromMonth = current
                if LedgerDate.day(of: today) > day, let date = LedgerDate.date(from: today),
                   let next = Calendar(identifier: .gregorian).date(byAdding: .month, value: 1, to: date) {
                    r.pausedFromMonth = LedgerDate.yearMonth(of: LedgerDate.isoString(from: next))
                }
            } else if !old.enabled && r.enabled {
                if let start = old.pausedFromMonth,
                   var date = LedgerDate.date(from: start + "-01"), let end = LedgerDate.date(from: current + "-01") {
                    var map = document.seededPeriodStates(forRuleAt: idx)
                    let cal = Calendar(identifier: .gregorian)
                    var addedSkip = false
                    while date < end {
                        let ym = LedgerDate.yearMonth(of: LedgerDate.isoString(from: date))
                        if r.periodStatus(for: ym) == nil {
                            map[ym] = RecurringPeriodRecord(status: .skipped)
                            addedSkip = true
                        }
                        guard let next = cal.date(byAdding: .month, value: 1, to: date) else { break }
                        date = next
                    }
                    if addedSkip || !map.isEmpty {
                        r.periodStates = map
                        r.recomputeLastHandledMonth()
                    }
                }
                r.pausedFromMonth = nil
            }
            document.recurringRules[idx] = r
        } else {
            if !r.enabled { r.pausedFromMonth = String(today.prefix(7)) }
            if r.createdMonth == nil { r.createdMonth = String(today.prefix(7)) }
            document.recurringRules.append(r)
        }
        scheduleSave()
        Haptics.success()
    }

    public func deleteRecurringRule(id: String) {
        document.deletedIds[id] = Date().timeIntervalSince1970
        document.recurringRules.removeAll { $0.id == id }
        scheduleSave()
    }

    public func confirmRecurringRule(_ rule: RecurringRule, forMonth ymOverride: String? = nil, existingTx: Transaction? = nil, now: Date = Date()) {
        let cal = Calendar.current
        let todayStr = LedgerDate.todayISO(now: now)
        let targetYM = ymOverride ?? LedgerDate.yearMonth(of: todayStr)
        let parts = targetYM.split(separator: "-")
        let y = parts.count == 2 ? (Int(parts[0]) ?? cal.component(.year, from: now)) : cal.component(.year, from: now)
        let m = parts.count == 2 ? (Int(parts[1]) ?? cal.component(.month, from: now)) : cal.component(.month, from: now)
        let maxDay = LedgerDate.daysInMonth(year: y, month: m, calendar: cal)
        let dueISO = String(format: "%04d-%02d-%02d", y, m, min(rule.dayOfMonth, maxDay))

        guard let idx = document.recurringRules.firstIndex(where: { $0.id == rule.id }),
              document.recurringRules[idx].enabled, rule.enabled,
              document.recurringRules[idx].accountId == rule.accountId,
              document.recurringRules[idx].toAccountId == rule.toAccountId,
              document.recurringRules[idx].type == rule.type,
              document.recurringRules[idx].dayOfMonth == rule.dayOfMonth,
              document.recurringRules[idx].amount == rule.amount,
              !document.recurringRules[idx].isHandled(in: targetYM),
              rule.amount > 0,
              document.validAccounts(rule.accountId, rule.toAccountId, rule.type) else {
            showToast("该期已处理或关联账户失效", isError: true); return
        }

        let nowTs = Date().timeIntervalSince1970
        if let snapshot = existingTx {
            guard let txIdx = document.transactions.firstIndex(where: { $0.id == snapshot.id }),
                  document.transactions[txIdx] == snapshot,
                  LedgerCalculator.canLinkBill(snapshot, to: rule, month: targetYM, today: todayStr) else {
                showToast("该流水已变更或不符合本期账单，请重新选择", isError: true)
                return
            }
            var existing = document.transactions[txIdx]
            existing.fixedRule = rule.id
            existing.updatedAt = nowTs
            document.transactions[txIdx] = existing
            var map = document.seededPeriodStates(forRuleAt: idx, excluding: targetYM)
            map[targetYM] = RecurringPeriodRecord(status: .confirmed, txId: existing.id, updatedAt: nowTs)
            document.recurringRules[idx].periodStates = map
            document.recurringRules[idx].recomputeLastHandledMonth()
            document.plan.revisions[rule.id] = nowTs
            scheduleSave()
            Haptics.success()
            showToast("已将「\(rule.title)」(\(targetYM)) 关联已有流水")
            return
        }

        // Prevent early confirmation from creating a future-dated tx that vanishes from today's balance while clearing reserve.
        let effectiveDate = min(dueISO, todayStr)
        let preferredId = "recurring-" + rule.id + "-" + targetYM
        let idTaken = document.transactions.contains(where: { $0.id == preferredId })
            || document.plan.trash.contains(where: { $0.id == preferredId })
        let txId = idTaken
            ? (preferredId + "-" + UUID().uuidString.prefix(6).lowercased())
            : preferredId
        var tx = Transaction(
            id: txId,
            date: effectiveDate,
            type: rule.type,
            category: rule.category,
            accountId: rule.accountId,
            toAccountId: rule.toAccountId,
            amount: rule.amount,
            note: rule.note.isEmpty ? rule.title : rule.note,
            include: true
        )
        tx.fixedRule = rule.id
        let beforeRev = revision
        upsertTransaction(tx)
        guard revision != beforeRev else { return }
        if let rIdx = document.recurringRules.firstIndex(where: { $0.id == rule.id }) {
            var map = document.seededPeriodStates(forRuleAt: rIdx, excluding: targetYM)
            map[targetYM] = RecurringPeriodRecord(status: .confirmed, txId: tx.id, updatedAt: nowTs)
            document.recurringRules[rIdx].periodStates = map
            document.recurringRules[rIdx].recomputeLastHandledMonth()
            document.plan.revisions[rule.id] = nowTs
            scheduleSave()
        }
    }

    public func skipRecurringRule(_ rule: RecurringRule, forMonth ymOverride: String? = nil, now: Date = Date()) {
        let targetYM = ymOverride ?? LedgerDate.yearMonth(of: LedgerDate.todayISO(now: now))
        guard let idx = document.recurringRules.firstIndex(where: { $0.id == rule.id }),
              document.recurringRules[idx].enabled, rule.enabled,
              document.recurringRules[idx].accountId == rule.accountId,
              document.recurringRules[idx].toAccountId == rule.toAccountId,
              document.recurringRules[idx].type == rule.type,
              document.recurringRules[idx].dayOfMonth == rule.dayOfMonth,
              document.recurringRules[idx].amount == rule.amount,
              !document.recurringRules[idx].isHandled(in: targetYM) else {
            showToast("该期已处理或账单已变更", isError: true)
            return
        }
        let nowTs = Date().timeIntervalSince1970
        var map = document.seededPeriodStates(forRuleAt: idx, excluding: targetYM)
        map[targetYM] = RecurringPeriodRecord(status: .skipped, txId: nil, updatedAt: nowTs)
        document.recurringRules[idx].periodStates = map
        document.recurringRules[idx].recomputeLastHandledMonth()
        document.plan.revisions[rule.id] = nowTs
        scheduleSave()
        Haptics.selection()
        showToast("已跳过 \(targetYM)「\(rule.title)」")
    }

    public func reopenRecurringRule(ruleId: String, forMonth ym: String) {
        guard let idx = document.recurringRules.firstIndex(where: { $0.id == ruleId }) else { return }
        let nowTs = Date().timeIntervalSince1970
        var map = document.seededPeriodStates(forRuleAt: idx, excluding: ym)
        map[ym] = RecurringPeriodRecord(status: .pending, updatedAt: nowTs)
        document.recurringRules[idx].periodStates = map
        if document.recurringRules[idx].lastHandledMonth == ym {
            document.recurringRules[idx].lastHandledMonth = nil
        }
        document.recurringRules[idx].recomputeLastHandledMonth()
        document.plan.revisions[ruleId] = nowTs
        scheduleSave()
        Haptics.selection()
        showToast("已恢复 \(ym)「\(document.recurringRules[idx].title)」待核对与预留")
    }

    public func unlinkRecurringRule(ruleId: String, forMonth ym: String, txId: String) {
        guard let rIdx = document.recurringRules.firstIndex(where: { $0.id == ruleId }) else { return }
        let nowTs = Date().timeIntervalSince1970
        if let tIdx = document.transactions.firstIndex(where: { $0.id == txId }),
           document.transactions[tIdx].fixedRule == ruleId {
            document.transactions[tIdx].fixedRule = nil
            document.transactions[tIdx].updatedAt = nowTs
        }
        var map = document.seededPeriodStates(forRuleAt: rIdx, excluding: ym)
        map[ym] = RecurringPeriodRecord(status: .pending, updatedAt: nowTs)
        document.recurringRules[rIdx].periodStates = map
        if document.recurringRules[rIdx].lastHandledMonth == ym {
            document.recurringRules[rIdx].lastHandledMonth = nil
        }
        document.recurringRules[rIdx].recomputeLastHandledMonth()
        document.plan.revisions[ruleId] = nowTs
        scheduleSave()
        Haptics.selection()
        showToast("已解除「\(document.recurringRules[rIdx].title)」关联，原流水已保留")
    }

    // MARK: - Import, Export, Backups & Reset

    public func handleIncomingFileURL(_ url: URL) {
        guard canUseBook, url.isFileURL else { return }
        let originalBook = bookID
        let maxBytes = 25 * 1024 * 1024
        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try await Task.detached {
                    let values = try url.resourceValues(forKeys: [.fileSizeKey])
                    if let size = values.fileSize, size > maxBytes {
                        throw LedgerStoreError.invalidDocument("导入文件超过 25 MB 限制")
                    }
                    return try Data(contentsOf: url)
                }.value
                guard !data.isEmpty else {
                    showToast("文件内容为空", isError: true)
                    return
                }
                guard data.count <= maxBytes else {
                    showToast("导入文件超过 25 MB 限制", isError: true)
                    return
                }
                guard bookID == originalBook else {
                    showToast("账本已切换，请重新选择导入文件",isError:true)
                    return
                }
                try await stageImport(data: data, filename: url.lastPathComponent)
            } catch {
                showToast("读取文件失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    public func stageImport(data: Data, filename: String, trusted: Bool = false, fromNetwork: Bool = false) async throws {
        guard !isStagingImport else {
            throw LedgerStoreError.invalidDocument("正在解析其他导入文件，请稍候")
        }
        guard data.count <= 25 * 1024 * 1024 else {
            throw LedgerStoreError.invalidDocument("导入文件超过 25 MB 限制")
        }
        isStagingImport = true
        defer { isStagingImport = false }
        let originalStore = store
        let originalBook = bookID
        func checkAccess() throws {
            guard originalStore === store, originalBook == bookID, canUseBook, pendingImport == nil,
                  !fromNetwork || (!hideAmounts && !isSceneInactive) else {
                throw LedgerStoreError.invalidDocument("账本已切换、已锁定或有其他导入待处理，请检查后重试")
            }
        }
        try checkAccess()
        let ext = (filename as NSString).pathExtension.lowercased()
        let incoming: LedgerDocument
        if ext == "xlsx" {
            incoming = try await Task.detached { try XlsxCodec.parse(data: data) }.value
        } else {
            incoming = try await store.decodeDocument(from: data, external: !trusted)
        }
        try LedgerStore.validate(incoming)
        try checkAccess()
        // Flush pending local edits and sync any concurrent Shortcut appends BEFORE building preview.
        await flushPendingSave()
        guard !dirty else {
            throw LedgerStoreError.invalidDocument("请先完成当前未保存修改，再进行导入预览")
        }
        try checkAccess()
        let diskLatest = try await originalStore.load()
        try checkAccess()
        guard !dirty, !writing else { throw LedgerStoreError.invalidDocument("账本刚刚有修改，请重新导入") }
        if diskLatest != baseline {
            document = diskLatest
            baseline = diskLatest
            recalculate()
        }
        importFailure = nil
        let merged = LedgerStore.merge(incoming: incoming, into: document)
        let diff = LedgerStore.analyzeImport(incoming: incoming, current: document, sourceName: filename, preview: merged, asOf: today)
        pendingImport = PendingImport(
            incoming: incoming,
            diff: diff,
            original: document,
            merged: merged,
            bookID: bookID,
            baseRevision: revision,
            baseDiskBaseline: baseline
        )
    }

    /// Resolves a merged or overwrite excess-refund conflict inside the active preview without auto-truncating amounts.
    public func resolvePendingImportRefundConflict(expenseId: String, resolution: RefundConflictResolution, mode: ImportMode = .merge) {
        guard let pending = pendingImport else { return }
        let nowTs = Date().timeIntervalSince1970
        func applyResolution(to doc: inout LedgerDocument) {
            switch resolution {
            case .keepSelectedRefunds(let keepIds):
                for i in doc.transactions.indices where doc.transactions[i].refundForTxId == expenseId {
                    if !keepIds.contains(doc.transactions[i].id) {
                        doc.transactions[i].include = false
                        doc.transactions[i].updatedAt = nowTs
                    }
                }
            case .convertRefundToOrdinaryIncome(let refundId):
                if let idx = doc.transactions.firstIndex(where: { $0.id == refundId }) {
                    doc.transactions[idx].refundForTxId = nil
                    doc.transactions[idx].offsetExpenseCategory = nil
                    if doc.transactions[idx].category == "退款" || doc.transactions[idx].category == "报销入账" {
                        doc.transactions[idx].category = "其他收入"
                    }
                    doc.transactions[idx].updatedAt = nowTs
                }
            case .excludeRefund(let refundId):
                if let idx = doc.transactions.firstIndex(where: { $0.id == refundId }) {
                    doc.transactions[idx].include = false
                    doc.transactions[idx].updatedAt = nowTs
                }
            }
            doc.reconcileOffsets([expenseId])
        }

        var updatedIncoming = pending.incoming
        var updatedMerged = pending.merged
        if mode == .overwrite {
            applyResolution(to: &updatedIncoming)
        } else {
            applyResolution(to: &updatedMerged)
        }
        let updatedDiff = LedgerStore.analyzeImport(
            incoming: updatedIncoming,
            current: pending.original,
            sourceName: pending.diff.sourceName,
            preview: updatedMerged,
            asOf: today
        )
        pendingImport = PendingImport(
            id: pending.id,
            incoming: updatedIncoming,
            diff: updatedDiff,
            original: pending.original,
            merged: updatedMerged,
            bookID: pending.bookID,
            baseRevision: pending.baseRevision,
            baseDiskBaseline: pending.baseDiskBaseline,
            refreshedNotice: pending.refreshedNotice
        )
        importFailure = nil
        if lastFailedImportID == pending.id {
            lastFailedImportID = nil
        }
    }

    private func refreshPendingImport(from pending: PendingImport, withDisk diskDoc: LedgerDocument, modDate: Date?, notice: String) {
        document = diskDoc
        baseline = diskDoc
        dirty = false
        lastKnownDiskModDate = modDate
        recalculate()
        let rebuiltMerged = LedgerStore.merge(incoming: pending.incoming, into: diskDoc)
        let rebuiltDiff = LedgerStore.analyzeImport(
            incoming: pending.incoming,
            current: diskDoc,
            sourceName: pending.diff.sourceName,
            preview: rebuiltMerged,
            asOf: today
        )
        pendingImport = PendingImport(
            id: pending.id,
            incoming: pending.incoming,
            diff: rebuiltDiff,
            original: diskDoc,
            merged: rebuiltMerged,
            bookID: bookID,
            baseRevision: revision,
            baseDiskBaseline: diskDoc,
            refreshedNotice: notice
        )
        if lastFailedImportID == pending.id {
            lastFailedImportID = nil
        }
    }

    public func applyPendingImport(mode: ImportMode) async {
        guard let pending = pendingImport else { return }
        guard !replacing else {
            importFailure = "正在处理其他任务，请稍候"
            return
        }
        replacing = true
        defer { replacing = false }
        do {
            guard pending.bookID == bookID else {
                throw LedgerStoreError.invalidDocument("已切换账本，请取消后重新导入")
            }
            let activeConflicts = (mode == .merge ? pending.merged : pending.incoming).refundConflicts()
            if !activeConflicts.isEmpty {
                throw LedgerStoreError.invalidDocument("存在 \(activeConflicts.count) 项超额或孤立退款冲突，请先在预览中处理后再确认导入")
            }
            await flushPendingSave()
            guard !dirty else {
                throw LedgerStoreError.invalidDocument("存在未保存的本地修改，请先处理")
            }
            guard isLoaded && isUnlocked && loadError == nil, pendingImport?.id == pending.id, bookID == pending.bookID else { return }
            if pending.original != document || pending.baseRevision != revision || pending.baseDiskBaseline != baseline {
                let latestMod = await store.ledgerModificationDate()
                refreshPendingImport(
                    from: pending,
                    withDisk: document,
                    modDate: latestMod,
                    notice: "预览期间当前账本发生了更新，已重新计算差异，请核对后再次确认。"
                )
                importFailure = nil
                showToast("账本已更新，已刷新导入预览，请再次确认")
                return
            }

            let target = mode == .merge ? pending.merged : pending.incoming
            let saved = try await store.commitImport(target, expectedBaseline: pending.baseDiskBaseline, reason: "导入前备份")
            baseline = saved
            document = saved
            isLoaded = true
            loadError = nil
            lastKnownDiskModDate = await store.ledgerModificationDate()
            undoSnapshot = nil
            saveStatusText = "已保存"
            saveBannerState = .saved
            recalculate()

            lastImportID = pending.id
            lastFailedImportID = nil
            importFailure = nil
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
        } catch LedgerStoreError.diskChangedDuringImport(let latestDisk) {
            let latestMod = await store.ledgerModificationDate()
            refreshPendingImport(
                from: pending,
                withDisk: latestDisk,
                modDate: latestMod,
                notice: "预览期间检测到其他入口（如快捷指令）写入了新记录，已自动纳入最新预览，请核对后再次确认。"
            )
            importFailure = nil
            showToast("检测到新记录，已刷新导入预览，请再次确认")
        } catch {
            lastFailedImportID = pending.id
            importFailure = error.localizedDescription
            showToast("导入保存失败：\(error.localizedDescription)", isError: true)
        }
    }

    public func exportJSONData() async throws -> Data {
        await flushPendingSave()
        return try await store.encodeDocument(document)
    }

    public func exportXLSXData() async throws -> Data {
        await flushPendingSave()
        let snapshot = document
        return try await Task.detached { try XlsxCodec.build(document: snapshot) }.value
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
            let restored = try await store.loadBackup(info)
            try await replaceBook(restored, reason: "恢复前备份")
            Haptics.success()
            showToast("已恢复到所选快照")
        } catch {
            if !isLoaded { loadError = error.localizedDescription }
            showToast("恢复快照失败：\(error.localizedDescription)", isError: true)
        }
    }

    public func deleteBackup(_ info: BackupInfo) async {
        try? await store.deleteBackup(info)
    }

    public func resetToEmpty() async {
        do {
            try await replaceBook(.empty(), reason: "清空前备份")
            Haptics.warning()
            showToast("已清空为空白账本（原数据已备份）")
        } catch {
            showToast("清空失败：\(error.localizedDescription)", isError: true)
        }
    }

    func restoreItem(_ item: TrashItem) {
        guard !document.transactions.contains(where: { $0.id == item.id }) else {
            showToast("账本中已存在相同编号的流水，无法重复恢复", isError: true)
            return
        }
        // Strip orphaned `-payoff` link if the associated loan is no longer settled (prevents double-deduction / payoff deadlock).
        var sanitizedItem = item
        if let payKey = sanitizedItem.row.paymentKey, payKey.hasSuffix("-payoff") {
            let matchingSettledLoan = document.plan.loans.first { "\($0.id)-payoff" == payKey && $0.payoff != nil }
            if matchingSettledLoan == nil {
                sanitizedItem.row.paymentKey = nil
                if let origCat = sanitizedItem.row.originalCategoryBeforeLoanLink, !origCat.isEmpty {
                    sanitizedItem.row.category = origCat
                    sanitizedItem.row.originalCategoryBeforeLoanLink = nil
                }
            }
        }
        if let conflictMsg = document.validateRefundInvariants(for: document.transactions + [sanitizedItem.row]) {
            showToast(conflictMsg, isError: true)
            return
        }
        if let recurringConflict = document.recurringSettlementConflict(for: sanitizedItem.row, asOf: today) {
            showToast(recurringConflict, isError: true)
            return
        }
        if let loanConflict = document.loanPaymentConflict(for: sanitizedItem.row, asOf: today, in: document.transactions + [sanitizedItem.row]) {
            showToast(loanConflict, isError: true)
            return
        }
        document.recover(sanitizedItem)
        _ = document.syncRecurringState(for: sanitizedItem.row, asOf: today)
        scheduleSave()
        Haptics.success()
        showToast("已从回收站恢复「\(sanitizedItem.row.category)」")
    }

    func clearTrash() {
        guard !document.plan.trash.isEmpty else { return }
        document.plan.trash.removeAll()
        scheduleSave()
        Haptics.warning()
        showToast("已清空回收站")
    }

    // Saving stamps creation and edit times. Present exactly the row committed to the ledger.
    func recordedIncome(id: String) -> Transaction? {
        document.transactions.first { $0.id == id && $0.canDistribute(on: today) }
    }

    func commitSplit(income: Transaction, previous: [Allocation], rows: [Allocation], draft: Bool,
                     schemeName: String = "", rules: [Distribution] = [], remove: Bool = false) async -> Bool {
        let saved = await commitAtomicMutation { doc in
            if let reason = doc.replaceSplit(income: income, previous: previous, rows: rows,
                                              draft: draft, today: today, remove: remove) { return reason }
            if !schemeName.isEmpty {
                guard !rules.isEmpty else { return "请先填写分配项目" }
                doc.saveScheme(name: schemeName, category: income.category, rules: rules)
            }
            return nil
        }
        if saved { showToast(remove ? "已撤销分配" : (draft ? "已保存草稿" : "已保存分配，请按实际转账核对")) }
        return saved
    }

    func removeScheme(_ name: String) {
        undoSnapshot = document
        document.saveScheme(name: name, category: "", rules: [])
        scheduleSave()
        showToast("已删除方案，历史分配保留", canUndo: true)
    }

    private func protectSplit(_ ids: Set<String>) -> Bool {
        guard document.allocations.contains(where: { row in
            if let source = document.incomeReference(for: row) { return ids.contains(source) }
            return false
        }) else { return false }
        showToast("收入已有分配，请先到「资产 → 分配收入」撤销这笔分配", isError: true)
        return true
    }

    func applyDistribution(_ list: [Allocation]) {
        undoSnapshot = document
        for a in list { upsertAllocation(a) }
        showToast("已生成分配计划", canUndo: true)
    }

    func link(_ a: Allocation, existing: Transaction? = nil) {
        guard a.fromAccountId != a.toAccountId, a.draft != true, document.allocations.contains(a) else { return }
        if let id = document.incomeReference(for: a) {
            guard let tx = document.transactions.first(where: { $0.id == id }), tx.canDistribute(on: today),
                  tx.accountId == a.fromAccountId, document.allocationState(tx) == .complete else {
                showToast("请先核对这笔收入的完整分配", isError: true)
                return
            }
        }
        if let existing {
            let status = document.allocationLinkStatus(for: a, asOf: today)
            let remaining: Int64
            switch status {
            case .unlinked: remaining = MoneyMath.toCents(a.amount)
            case .partial(_, _, let rest): remaining = rest
            default: return
            }
            guard existing.date <= today, existing.fixedRule == nil, existing.balanceOnly != true,
                  MoneyMath.toCents(existing.amount) <= remaining,
                  document.candidateTransfers(for: a, cycleStart: nil, cycleEnd: nil, includeHistory: true).contains(existing)
            else { showToast("流水已变动或超出待转金额，请重新核对", isError: true); return }
            var t = existing
            t.sourceAllocation = a.id
            upsertTransaction(t)
            return
        }
        let status = document.allocationLinkStatus(for: a, asOf: today)
        let remainingAmount: Double
        switch status {
        case .unlinked:
            remainingAmount = a.amount
        case .partial(_, _, let remCents) where remCents > 0:
            remainingAmount = MoneyMath.fromCents(remCents)
        default:
            return
        }
        var t = Transaction(date: document.incomeReference(for: a) == nil ? a.date : today, type: .transfer, category: "资金划转", accountId: a.fromAccountId, toAccountId: a.toAccountId, amount: remainingAmount, note: a.note)
        t.sourceAllocation = a.id
        upsertTransaction(t)
    }

    func unlinkAllocation(_ allocationId: String) {
        let nowTs = Date().timeIntervalSince1970
        var changed = false
        for i in document.transactions.indices where document.transactions[i].sourceAllocation == allocationId {
            document.transactions[i].sourceAllocation = nil
            document.transactions[i].updatedAt = nowTs
            changed = true
        }
        if changed {
            scheduleSave()
            Haptics.selection()
            showToast("已解除分配与流水的关联")
        }
    }

    func syncAllocationAmountWithLinkedTx(_ allocationId: String) {
        guard let idx = document.allocations.firstIndex(where: { $0.id == allocationId }) else { return }
        guard document.incomeReference(for: document.allocations[idx]) == nil else {
            showToast("请在整笔收入中调整，保证总额一致", isError: true)
            return
        }
        let linked = document.transactions.filter { $0.sourceAllocation == allocationId }
        guard let sample = linked.first, sample.toAccountId != nil,
              linked.allSatisfy({ $0.include && $0.type == .transfer && $0.isPendingPlanned != true &&
                    $0.balanceOnly != true && $0.date <= today && $0.accountId == sample.accountId &&
                    $0.toAccountId == sample.toAccountId }) else {
            showToast("请先解除方向不一致或尚未生效的转账关联", isError: true)
            return
        }
        let totalCents = linked.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
        guard totalCents > 0 else {
            showToast("暂无可同步的有效实记转账，请先确认计划转账或解除关联", isError: true)
            return
        }
        document.allocations[idx].amount = MoneyMath.fromCents(totalCents)
        if let first = linked.first, first.toAccountId != nil {
            document.allocations[idx].fromAccountId = first.accountId
            document.allocations[idx].toAccountId = first.toAccountId ?? document.allocations[idx].toAccountId
        }
        document.plan.revisions[allocationId] = Date().timeIntervalSince1970
        scheduleSave()
        Haptics.success()
        showToast("已按实际划转同步更新分配计划")
    }

    func editBudget(category: String?, amount: Double, onlyMonth: Bool) {
        let safeAmount = amount.isFinite ? MoneyMath.round2(max(0, amount)) : 0
        let ym = String(format: "%04d-%02d", selectedYear, selectedMonth)
        let nowTs = Date().timeIntervalSince1970
        if onlyMonth && selectedMonth != 0 {
            if let category {
                document.plan.byCategory[ym, default: [:]][category] = safeAmount
                document.plan.revisions["budget:c:\(ym):\(category)"] = nowTs
            } else {
                if safeAmount == 0 {
                    clearMonthBudgetOverride(category: nil)
                    return
                }
                document.plan.monthly[ym] = safeAmount
                document.plan.revisions["budget:m:\(ym)"] = nowTs
            }
            document.plan.revisions["plan"] = nowTs
            scheduleSave()
        } else if let category { updateCategoryBudget(name: category, budget: safeAmount) }
        else { setMonthlyTotalBudget(safeAmount) }
    }

    func clearMonthBudgetOverride(category: String?) {
        guard selectedMonth != 0 else { return }
        let ym = String(format: "%04d-%02d", selectedYear, selectedMonth)
        let nowTs = Date().timeIntervalSince1970
        if let category {
            document.plan.byCategory[ym]?.removeValue(forKey: category)
            if document.plan.byCategory[ym]?.isEmpty == true {
                document.plan.byCategory.removeValue(forKey: ym)
            }
            document.plan.revisions["budget:c:\(ym):\(category)"] = nowTs
            showToast("已清除 \(selectedMonth) 月「\(category)」覆写，恢复默认月预算")
        } else {
            document.plan.monthly.removeValue(forKey: ym)
            document.plan.revisions["budget:m:\(ym)"] = nowTs
            showToast("已清除 \(selectedMonth) 月总预算覆写，恢复默认规则")
        }
        document.plan.revisions["plan"] = nowTs
        scheduleSave()
        Haptics.selection()
    }

    // MARK: - Unified Loan Installment Actions (Phase 1 C7)

    /// Re-verifies latest loan & installment state before creating a single new payment transaction.
    /// Safe against double-taps, stale sheets, or overwriting already-edited transactions.
    @discardableResult
    func confirmLoanInstallment(loanId: String, installmentId: String) -> Bool {
        guard let loan = document.plan.loans.first(where: { $0.id == loanId }) else {
            showToast("该贷款计划已不存在，请刷新后重试", isError: true)
            return false
        }
        guard document.activeAccounts.contains(where: { $0.id == loan.account }) else {
            showToast("扣款账户已归档或无效，请先恢复账户或更换贷款扣款账户", isError: true)
            return false
        }
        guard let freshPlan = try? PlanEngine.run(document, today: today),
              let debt = freshPlan.loans.first(where: { $0.id == loanId }),
              let inst = debt.items.first(where: { $0.id == installmentId }) else {
            showToast("该贷款期次已变更，请刷新后核对", isError: true)
            return false
        }
        guard !inst.paid else {
            showToast("本期贷款已入账，无需重复确认", isError: true)
            return false
        }
        guard inst.date <= today else {
            showToast("尚未到还款日（\(inst.date)），到期当天起可确认入账", isError: true)
            return false
        }
        if document.transactions.contains(where: { $0.paymentKey == inst.id && document.isEffectiveLoanPayment($0, asOf: today) }) {
            showToast("该期贷款已存在有效还款记录，不能重复确认", isError: true)
            return false
        }
        let preferredId = "payment-" + inst.id
        let idTaken = document.transactions.contains(where: { $0.id == preferredId })
            || document.plan.trash.contains(where: { $0.id == preferredId })
        let txId = idTaken
            ? (preferredId + "-" + UUID().uuidString.prefix(6).lowercased())
            : preferredId
        var payment = Transaction(
            id: txId,
            date: min(inst.date, today),
            type: .expense,
            category: "贷款还款",
            accountId: loan.account,
            amount: MoneyMath.fromCents(inst.cents),
            note: loan.name + " · 本金 " + MoneyMath.format(MoneyMath.fromCents(inst.principal)) + " 利息 " + MoneyMath.format(MoneyMath.fromCents(inst.interest))
        )
        payment.paymentKey = inst.id
        let before = revision
        upsertTransaction(payment)
        return revision != before
    }

    /// Links an existing eligible ordinary expense to a loan installment without creating a second transaction or changing balance.
    @discardableResult
    func linkLoanInstallment(loanId: String, installmentId: String, existingTx: Transaction) -> Bool {
        guard let loan = document.plan.loans.first(where: { $0.id == loanId }) else {
            showToast("该贷款计划已不存在", isError: true)
            return false
        }
        guard let freshPlan = try? PlanEngine.run(document, today: today),
              let debt = freshPlan.loans.first(where: { $0.id == loanId }),
              let inst = debt.items.first(where: { $0.id == installmentId }) else {
            showToast("该贷款期次已变更，请刷新后重试", isError: true)
            return false
        }
        guard !inst.paid else {
            showToast("本期贷款已入账，不能重复关联", isError: true)
            return false
        }
        guard let txIdx = document.transactions.firstIndex(where: { $0.id == existingTx.id }),
              document.transactions[txIdx] == existingTx else {
            showToast("所选流水已变动或不存在，请重新选择", isError: true)
            return false
        }
        let liveTx = document.transactions[txIdx]
        if let rejection = LedgerCalculator.loanLinkRejection(
            for: liveTx,
            loan: loan,
            installmentCents: inst.cents,
            in: document,
            today: today
        ) {
            showToast(rejection.message, isError: true)
            return false
        }
        var updated = liveTx
        if updated.category != "贷款还款" {
            updated.originalCategoryBeforeLoanLink = updated.category
            updated.category = "贷款还款"
        }
        updated.paymentKey = inst.id
        updated.updatedAt = Date().timeIntervalSince1970
        var candidate = document.transactions
        candidate[txIdx] = updated
        if let loanConflict = document.loanPaymentConflict(for: updated, asOf: today, in: candidate) {
            showToast(loanConflict, isError: true)
            return false
        }
        if let refundConflict = document.validateRefundInvariants(for: candidate) {
            showToast(refundConflict, isError: true)
            return false
        }
        undoSnapshot = document
        if !document.plan.archivedExpenses.contains("贷款还款"),
           !document.expenseCategories.contains(where: { $0.name == "贷款还款" }) {
            document.expenseCategories.append(ExpenseCategory(name: "贷款还款", budget: 0))
        }
        document.transactions[txIdx] = updated
        document.plan.revisions["loan:\(loanId)"] = updated.updatedAt ?? Date().timeIntervalSince1970
        scheduleSave()
        Haptics.success()
        showToast("已关联「\(loan.name)」还款（未重复扣减余额）")
        return true
    }

    /// Detaches a transaction from a loan installment while keeping the original transaction and balance untouched.
    @discardableResult
    func unlinkLoanInstallment(loanId: String, installmentId: String, txId: String) -> Bool {
        guard let txIdx = document.transactions.firstIndex(where: { $0.id == txId }),
              document.transactions[txIdx].paymentKey == installmentId else {
            showToast("未找到对应的贷款关联流水", isError: true)
            return false
        }
        undoSnapshot = document
        let nowTs = Date().timeIntervalSince1970
        document.transactions[txIdx].paymentKey = nil
        if let origCat = document.transactions[txIdx].originalCategoryBeforeLoanLink, !origCat.isEmpty {
            document.transactions[txIdx].category = origCat
            document.transactions[txIdx].originalCategoryBeforeLoanLink = nil
        }
        document.transactions[txIdx].updatedAt = nowTs
        document.plan.revisions["loan:\(loanId)"] = nowTs
        scheduleSave()
        Haptics.selection()
        showToast("已解除关联（原流水和余额不变），本期已恢复待还，满足条件时将恢复预留")
        return true
    }

    // MARK: - Phase 3 (B6) History-Locked Loan Editing & Full Early Payoff

    private func activePayoffLoanName(for tx: Transaction) -> String? {
        for loan in document.plan.loans {
            guard let po = loan.payoff else { continue }
            let payoffKey = "\(loan.id)-payoff"
            if tx.id == po.txId || tx.paymentKey == payoffKey {
                return loan.name
            }
        }
        return nil
    }

    private func clearLoanPayoffs(forRemoved removed: [Transaction]) -> String? {
        let removedIds = Set(removed.map(\.id))
        let removedPayKeys = Set(removed.compactMap(\.paymentKey))
        let nowTs = Date().timeIntervalSince1970
        var lastReopenedName: String? = nil
        for i in document.plan.loans.indices {
            guard let po = document.plan.loans[i].payoff else { continue }
            let payoffKey = "\(document.plan.loans[i].id)-payoff"
            if removedIds.contains(po.txId) || removedPayKeys.contains(payoffKey) {
                document.plan.loans[i].payoff = nil
                document.plan.revisions["loan:\(document.plan.loans[i].id)"] = nowTs
                lastReopenedName = document.plan.loans[i].name
            }
        }
        return lastReopenedName
    }

    /// Computes exact remaining principal immediately before `effectiveIndex`, honoring prior principal calibrations and locked periods.
    func remainingPrincipalBefore(effectiveIndex: Int, for loanId: String, in doc: LedgerDocument? = nil) -> Int64? {
        let targetDoc = doc ?? document
        guard let loan = targetDoc.plan.loans.first(where: { $0.id == loanId }),
              let plan = try? PlanEngine.run(targetDoc, today: today),
              let debt = plan.loans.first(where: { $0.id == loanId }) else {
            return nil
        }
        var remaining = loan.principal
        let bound = min(max(0, effectiveIndex), debt.items.count)
        for i in 0..<bound {
            if loan.principalAdjustmentIndex == i, let adj = loan.principalAdjustmentCents {
                remaining = max(0, adj)
            }
            remaining = max(0, remaining - debt.items[i].principal)
        }
        if loan.principalAdjustmentIndex == effectiveIndex, let adj = loan.principalAdjustmentCents {
            remaining = max(0, adj)
        }
        return remaining
    }

    /// Commits a whole financial operation atomically to disk under `replacing` serialization.
    /// Re-validates against post-flush state and rolls back cleanly on write failure so no partial update remains.
    @discardableResult
    private func commitAtomicMutation(_ validateAndMutate: (inout LedgerDocument) -> String?) async -> Bool {
        guard isLoaded, loadError == nil else {
            showToast("账本尚未就绪，请稍后重试", isError: true)
            return false
        }
        guard !replacing else {
            showToast("正在执行另一项账本保存，请稍后重试", isError: true)
            return false
        }
        replacing = true
        defer { replacing = false }
        let expectedBook = bookID

        if dirty {
            await flushPendingSave()
            guard !dirty else {
                showToast("前序待保存数据写入失败，已中止操作以防状态不一致", isError: true)
                return false
            }
        }
        while writing {
            do { try await Task.sleep(for: .milliseconds(15)) } catch { return false }
        }
        guard bookID == expectedBook else {
            showToast("账本已切换，已中止本次更新", isError: true)
            return false
        }

        let snapshotBefore = document
        let undoBefore = undoSnapshot
        let dirtyBefore = dirty
        let revBefore = revision

        var candidate = document
        if let errorMsg = validateAndMutate(&candidate) {
            showToast(errorMsg, isError: true)
            return false
        }

        undoSnapshot = document
        document = candidate
        saveTask?.cancel()
        saveTask = nil
        dirty = true
        writing = true
        defer { writing = false }

        do {
            let saved = try await store.commit(document, baseline: baseline)
            baseline = saved
            if document == candidate {
                document = saved
            } else {
                document.absorbAppends(saved, since: candidate)
            }
            dirty = document != saved
            lastKnownDiskModDate = await store.ledgerModificationDate()
            if dirty {
                scheduleSave()
            } else {
                saveStatusText = "已保存"
                saveBannerState = .saved
                recalculate()
            }
            return true
        } catch {
            document = snapshotBefore
            undoSnapshot = undoBefore
            dirty = dirtyBefore
            revision = revBefore
            saveStatusText = "保存失败"
            saveBannerState = .failed(error.localizedDescription)
            recalculate()
            showToast("写入失败，已回滚且未留下部分更新：\(error.localizedDescription)", isError: true)
            return false
        }
    }

    /// Evaluates whether financial parameter editing (APR/installment/term/day/principal) is blocked by unresolved history issues.
    func loanEditBlockers(for loanId: String, effectiveIndex: Int) -> [String] {
        guard let loan = document.plan.loans.first(where: { $0.id == loanId }) else {
            return ["未找到该贷款计划"]
        }
        guard let plan = try? PlanEngine.run(document, today: today),
              let debt = plan.loans.first(where: { $0.id == loanId }) else {
            return ["无法读取贷款当前计算结果"]
        }
        var blockers: [String] = []
        if loan.payoff != nil || debt.isSettled {
            blockers.append("该贷款已结清归档，如需调整请先撤销结清。")
            return blockers
        }
        let paidIndices = debt.items.enumerated().compactMap { $0.element.paid ? $0.offset : nil }
        if paidIndices != Array(0..<paidIndices.count) {
            blockers.append("已还期次存在不连续/跳期记录，请先在还款明细中核对后再调整利率或月供。")
        }
        if effectiveIndex < paidIndices.count {
            blockers.append("生效期不能早于已还期次（需从第 \(paidIndices.count + 1) 期起生效）。")
        }
        if debt.items.contains(where: { !$0.paid && $0.date < today }) {
            blockers.append("存在逾期未核对的期次，请先核对或关联已还期次后再修改未来参数。")
        }
        let loanTxPrefix = loan.id + "-"
        for tx in document.transactions where tx.paymentKey?.hasPrefix(loanTxPrefix) == true {
            let hasDispute = tx.reimburseStatus != nil
                || document.settledCents(tx.id) > 0
                || document.transactions.contains(where: { $0.refundForTxId == tx.id })
            if hasDispute {
                blockers.append("已还期次流水存在报销或关联退款争议，请先核对退款记录后再调整参数。")
                break
            }
        }
        for i in 0..<min(effectiveIndex, debt.items.count) where debt.items[i].paid {
            let itemId = debt.items[i].id
            let hasActiveTx = document.transactions.contains {
                $0.paymentKey == itemId && document.isEffectiveLoanPayment($0, asOf: today)
            }
            if !hasActiveTx {
                blockers.append("第 \(i + 1) 期缺少可核对的实记流水，历史数据不足，请先核对。")
                break
            }
        }
        return blockers
    }

    /// Pure candidate builder shared by `EditLoanSheet` live preview and `updateLoanPlan` commit.
    func buildEditedLoan(
        loanId: String,
        newName: String,
        newAccount: String,
        newPrincipal: Int64? = nil,
        newStart: String? = nil,
        newApr: Int64,
        newInstallment: Int64,
        newTerm: Int,
        newDay: Int,
        effectiveIndex: Int,
        adjustedRemainingPrincipal: Int64? = nil,
        principalAdjustReason: String? = nil
    ) -> Result<Loan, LedgerStoreError> {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return .failure(.invalidDocument("贷款名称不能为空"))
        }
        guard let original = document.plan.loans.first(where: { $0.id == loanId }) else {
            return .failure(.invalidDocument("未找到该贷款计划"))
        }
        guard document.activeAccounts.contains(where: { $0.id == newAccount }) else {
            return .failure(.invalidDocument("扣款账户必须为活跃账户"))
        }
        guard (0...10000).contains(newApr), newInstallment > 0, (1...600).contains(newTerm), (1...31).contains(newDay) else {
            return .failure(.invalidDocument("请核对利率、月供、期数与还款日输入"))
        }
        guard let currentPlan = try? PlanEngine.run(document, today: today),
              let currentDebt = currentPlan.loans.first(where: { $0.id == loanId }) else {
            return .failure(.invalidDocument("无法计算当前贷款进度"))
        }
        if original.payoff != nil || currentDebt.isSettled {
            return .failure(.invalidDocument("已结清贷款不可直接编辑，请先撤销结清"))
        }

        // Case A: No paid history at all -> allow full parameter edit cleanly.
        if currentDebt.done == 0 {
            let finalPrincipal = newPrincipal ?? original.principal
            guard finalPrincipal > 0 else {
                return .failure(.invalidDocument("本金必须大于 0"))
            }
            guard Double(newInstallment) > Double(finalPrincipal) * Double(newApr) / 120000.0 else {
                return .failure(.invalidDocument("每期月供必须高于首月估算利息"))
            }
            var updated = original
            updated.name = trimmedName
            updated.account = newAccount
            updated.principal = finalPrincipal
            updated.installment = newInstallment
            updated.apr = newApr
            updated.term = newTerm
            updated.day = newDay
            if let s = newStart, !s.isEmpty { updated.start = s }
            updated.lockedHistory = nil
            updated.principalAdjustmentIndex = nil
            updated.principalAdjustmentCents = nil
            updated.principalAdjustmentReason = nil
            return .success(updated)
        }

        // Case B: Has paid history. Determine if only name / future account changed.
        let derivedRemaining = remainingPrincipalBefore(effectiveIndex: effectiveIndex, for: loanId) ?? currentDebt.remaining
        let principalAdjChanged: Bool = {
            guard let adj = adjustedRemainingPrincipal else { return false }
            return adj != derivedRemaining
        }()
        let financialParamsChanged = (newApr != original.apr)
            || (newInstallment != original.installment)
            || (newTerm != original.term)
            || (newDay != original.day)
            || principalAdjChanged

        var updated = original
        updated.name = trimmedName
        updated.account = newAccount

        guard financialParamsChanged else {
            // Name & future deduction card change only -> preserve history untouched!
            return .success(updated)
        }

        let blockers = loanEditBlockers(for: loanId, effectiveIndex: effectiveIndex)
        if let firstBlocker = blockers.first {
            return .failure(.invalidDocument(firstBlocker))
        }
        guard newTerm >= effectiveIndex + 1 else {
            return .failure(.invalidDocument("调整后总期数不能少于 \(effectiveIndex + 1) 期"))
        }

        // Lock all periods `< effectiveIndex` preserving existing locked entries, pruning any future unpaid locks `>= effectiveIndex`.
        var existingLocked = Dictionary((original.lockedHistory ?? []).map { ($0.index, $0) }, uniquingKeysWith: { _, latest in latest })
        existingLocked = existingLocked.filter { $0.key < effectiveIndex }
        for i in 0..<min(effectiveIndex, currentDebt.items.count) {
            if existingLocked[i] == nil {
                let item = currentDebt.items[i]
                let tx = document.transactions.first { $0.paymentKey == item.id && document.isEffectiveLoanPayment($0, asOf: today) }
                existingLocked[i] = LoanHistoryEntry(
                    index: i,
                    date: item.date,
                    principal: item.principal,
                    interest: item.interest,
                    cents: item.cents,
                    account: tx?.accountId ?? original.account,
                    estimated: true
                )
            }
        }
        let sortedLocks = existingLocked.values.sorted { $0.index < $1.index }
        let effectiveRemaining: Int64
        if principalAdjChanged, let adj = adjustedRemainingPrincipal {
            let reason = (principalAdjustReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !reason.isEmpty else {
                return .failure(.invalidDocument("校准剩余本金时必须填写差额原因（避免将实际提前还本当成表单改数）"))
            }
            guard adj > 0 else {
                return .failure(.invalidDocument("剩余本金需大于 0；若已全额还清请使用「全额提前结清」"))
            }
            updated.principalAdjustmentCents = adj
            updated.principalAdjustmentIndex = effectiveIndex
            updated.principalAdjustmentReason = reason
            effectiveRemaining = adj
        } else {
            if let oldAdjIdx = updated.principalAdjustmentIndex, oldAdjIdx > effectiveIndex {
                updated.principalAdjustmentIndex = nil
                updated.principalAdjustmentCents = nil
                updated.principalAdjustmentReason = nil
            }
            effectiveRemaining = derivedRemaining
        }

        guard effectiveRemaining > 0 else {
            return .failure(.invalidDocument("剩余本金为 0，无需调整未来期参数"))
        }
        guard Double(newInstallment) > Double(effectiveRemaining) * Double(newApr) / 120000.0 else {
            return .failure(.invalidDocument("调整后月供必须高于生效期首月估算利息"))
        }

        updated.lockedHistory = sortedLocks
        updated.apr = newApr
        updated.installment = newInstallment
        updated.term = newTerm
        updated.day = newDay
        let rev = LoanRevisionRecord(
            effectiveIndex: effectiveIndex,
            changedAt: Date().timeIntervalSince1970,
            apr: newApr,
            installment: newInstallment,
            term: newTerm,
            day: newDay,
            account: newAccount,
            principalBefore: derivedRemaining,
            adjustedPrincipal: principalAdjChanged ? effectiveRemaining : nil,
            principalAdjustReason: principalAdjChanged ? updated.principalAdjustmentReason : nil
        )
        var revs = original.revisions ?? []
        revs.append(rev)
        updated.revisions = revs
        return .success(updated)
    }

    @discardableResult
    func updateLoanPlan(
        loanId: String,
        newName: String,
        newAccount: String,
        newPrincipal: Int64? = nil,
        newStart: String? = nil,
        newApr: Int64,
        newInstallment: Int64,
        newTerm: Int,
        newDay: Int,
        effectiveIndex: Int,
        adjustedRemainingPrincipal: Int64? = nil,
        principalAdjustReason: String? = nil
    ) async -> Bool {
        var committedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let ok = await commitAtomicMutation { doc in
            let built = buildEditedLoan(
                loanId: loanId,
                newName: newName,
                newAccount: newAccount,
                newPrincipal: newPrincipal,
                newStart: newStart,
                newApr: newApr,
                newInstallment: newInstallment,
                newTerm: newTerm,
                newDay: newDay,
                effectiveIndex: effectiveIndex,
                adjustedRemainingPrincipal: adjustedRemainingPrincipal,
                principalAdjustReason: principalAdjustReason
            )
            switch built {
            case .failure(let err):
                return err.localizedDescription
            case .success(let editedLoan):
                guard let idx = doc.plan.loans.firstIndex(where: { $0.id == loanId }) else {
                    return "未找到该贷款计划"
                }
                doc.plan.loans[idx] = editedLoan
                doc.plan.revisions["loan:\(loanId)"] = Date().timeIntervalSince1970
                committedName = editedLoan.name
                return nil
            }
        }
        if ok {
            Haptics.success()
            showToast("已更新贷款计划「\(committedName)」（已还历史保持不变）")
        }
        return ok
    }

    /// Full early payoff: supports either creating one actual payoff expense or linking an existing eligible ordinary expense.
    @discardableResult
    func settleLoanEarly(
        loanId: String,
        date: String,
        accountId: String,
        principalCents: Int64,
        interestCents: Int64,
        feeCents: Int64,
        totalCents: Int64,
        note: String = "",
        existingTx: Transaction? = nil
    ) async -> Bool {
        var settledLoanName = ""
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)

        let ok = await commitAtomicMutation { doc in
            guard let loanIdx = doc.plan.loans.firstIndex(where: { $0.id == loanId }) else {
                return "未找到该贷款计划"
            }
            let loan = doc.plan.loans[loanIdx]
            settledLoanName = loan.name
            guard loan.payoff == nil else {
                return "该贷款已完成提前结清，请勿重复提交"
            }
            guard date <= today else {
                return "未来日期不能立即标记为已结清，请在结清当天或之后确认"
            }
            guard doc.activeAccounts.contains(where: { $0.id == accountId }) else {
                return "请选择有效的活跃扣款账户"
            }
            guard totalCents > 0, totalCents <= 999_999_999_999, principalCents >= 0, interestCents >= 0,
                  principalCents + interestCents + feeCents == totalCents else {
                return "结清总额必须等于「剩余本金 + 当期利息 + 手续费/减免」且在有效范围内"
            }
            guard let currentPlan = try? PlanEngine.run(doc, today: today),
                  let currentDebt = currentPlan.loans.first(where: { $0.id == loanId }),
                  !currentDebt.isSettled else {
                return "该贷款已结清或无剩余待还本金"
            }

            let payoffKey = "\(loan.id)-payoff"
            if doc.transactions.contains(where: { $0.paymentKey == payoffKey && doc.isEffectiveLoanPayment($0, asOf: today) }) {
                return "已存在该贷款的有效结清流水，避免重复结清"
            }

            var existingLocked = Dictionary((loan.lockedHistory ?? []).map { ($0.index, $0) }, uniquingKeysWith: { _, latest in latest })
            for (i, item) in currentDebt.items.enumerated() where item.paid {
                if existingLocked[i] == nil {
                    let tx = doc.transactions.first { $0.paymentKey == item.id && doc.isEffectiveLoanPayment($0, asOf: today) }
                    existingLocked[i] = LoanHistoryEntry(
                        index: i,
                        date: item.date,
                        principal: item.principal,
                        interest: item.interest,
                        cents: item.cents,
                        account: tx?.accountId ?? loan.account,
                        estimated: true
                    )
                }
            }
            let sortedLocks = existingLocked.values.sorted { $0.index < $1.index }
            let nowTs = Date().timeIntervalSince1970

            if let targetExisting = existingTx {
                guard let txIdx = doc.transactions.firstIndex(where: { $0.id == targetExisting.id }),
                      doc.transactions[txIdx] == targetExisting else {
                    return "所选已有支出已变更或不存在，请重新选择"
                }
                var accountScopedLoan = loan
                accountScopedLoan.account = accountId
                if let rejection = LedgerCalculator.loanLinkRejection(
                    for: doc.transactions[txIdx],
                    loan: accountScopedLoan,
                    installmentCents: totalCents,
                    in: doc,
                    today: today
                ) {
                    return rejection.message
                }
                let effectiveDate = doc.transactions[txIdx].date
                let payoffRec = LoanPayoffRecord(
                    date: effectiveDate,
                    account: accountId,
                    totalCents: totalCents,
                    principalCents: principalCents,
                    interestCents: interestCents,
                    feeCents: feeCents,
                    txId: targetExisting.id,
                    linkedExisting: true,
                    settledAt: nowTs,
                    note: trimmedNote.isEmpty ? nil : trimmedNote
                )
                if !doc.plan.archivedExpenses.contains("贷款还款"),
                   !doc.expenseCategories.contains(where: { $0.name == "贷款还款" }) {
                    doc.expenseCategories.append(ExpenseCategory(name: "贷款还款", budget: 0))
                }
                if doc.transactions[txIdx].category != "贷款还款" {
                    doc.transactions[txIdx].originalCategoryBeforeLoanLink = doc.transactions[txIdx].category
                    doc.transactions[txIdx].category = "贷款还款"
                }
                doc.transactions[txIdx].paymentKey = payoffKey
                doc.transactions[txIdx].updatedAt = nowTs
                if !sortedLocks.isEmpty { doc.plan.loans[loanIdx].lockedHistory = sortedLocks }
                doc.plan.loans[loanIdx].payoff = payoffRec
                doc.plan.revisions["loan:\(loanId)"] = nowTs
                return nil
            } else {
                let preferredId = "payoff-" + loan.id
                let idTaken = doc.transactions.contains(where: { $0.id == preferredId })
                    || doc.plan.trash.contains(where: { $0.id == preferredId })
                let txId = idTaken ? (preferredId + "-" + UUID().uuidString.prefix(6).lowercased()) : preferredId
                let feePart: String = {
                    if feeCents > 0 { return " 手续费 " + MoneyMath.format(MoneyMath.fromCents(feeCents)) }
                    if feeCents < 0 { return " 减免 " + MoneyMath.format(MoneyMath.fromCents(-feeCents)) }
                    return ""
                }()
                let defaultNote = "\(loan.name) 提前结清 · 本金 \(MoneyMath.format(MoneyMath.fromCents(principalCents))) 利息 \(MoneyMath.format(MoneyMath.fromCents(interestCents)))\(feePart)"
                var payoffTx = Transaction(
                    id: txId,
                    date: date,
                    type: .expense,
                    category: "贷款还款",
                    accountId: accountId,
                    amount: MoneyMath.fromCents(totalCents),
                    note: trimmedNote.isEmpty ? defaultNote : trimmedNote,
                    include: true,
                    createdAt: nowTs,
                    updatedAt: nowTs
                )
                payoffTx.paymentKey = payoffKey
                let payoffRec = LoanPayoffRecord(
                    date: date,
                    account: accountId,
                    totalCents: totalCents,
                    principalCents: principalCents,
                    interestCents: interestCents,
                    feeCents: feeCents,
                    txId: txId,
                    linkedExisting: false,
                    settledAt: nowTs,
                    note: trimmedNote.isEmpty ? nil : trimmedNote
                )
                if !doc.plan.archivedExpenses.contains("贷款还款"),
                   !doc.expenseCategories.contains(where: { $0.name == "贷款还款" }) {
                    doc.expenseCategories.append(ExpenseCategory(name: "贷款还款", budget: 0))
                }
                doc.transactions.append(payoffTx)
                doc.deletedIds.removeValue(forKey: txId)
                doc.plan.trash.removeAll { $0.id == txId }
                if !sortedLocks.isEmpty { doc.plan.loans[loanIdx].lockedHistory = sortedLocks }
                doc.plan.loans[loanIdx].payoff = payoffRec
                doc.plan.revisions["loan:\(loanId)"] = nowTs
                return nil
            }
        }
        if ok {
            Haptics.success()
            showToast(existingTx != nil
                      ? "已关联结清支出并归档「\(settledLoanName)」（未重复扣减余额）"
                      : "已完成「\(settledLoanName)」全额提前结清，后续预留与提醒已清除")
        }
        return ok
    }

    /// Reverts a full early payoff, either keeping the actual expense (unlinked) or moving it to Trash (cleaned of payoff key).
    @discardableResult
    func undoLoanPayoff(loanId: String, deleteTransaction: Bool) async -> Bool {
        var targetLoanName = ""
        let ok = await commitAtomicMutation { doc in
            guard let lIdx = doc.plan.loans.firstIndex(where: { $0.id == loanId }),
                  let payoff = doc.plan.loans[lIdx].payoff else {
                return "该贷款当前没有可撤销的提前结清记录"
            }
            targetLoanName = doc.plan.loans[lIdx].name
            let payoffKey = "\(loanId)-payoff"
            let matchingIndices = doc.transactions.indices.filter {
                doc.transactions[$0].id == payoff.txId || doc.transactions[$0].paymentKey == payoffKey
            }
            if deleteTransaction {
                for tIdx in matchingIndices {
                    let txId = doc.transactions[tIdx].id
                    if doc.transactions.contains(where: { $0.refundForTxId == txId }) {
                        return "该结清流水存在关联退款，请先删除关联退款或选择保留原流水撤销"
                    }
                }
            }
            let nowTs = Date().timeIntervalSince1970
            doc.plan.loans[lIdx].payoff = nil
            doc.plan.revisions["loan:\(loanId)"] = nowTs
            for tIdx in matchingIndices.reversed() {
                if deleteTransaction {
                    var removed = doc.transactions.remove(at: tIdx)
                    removed.paymentKey = nil
                    if let origCat = removed.originalCategoryBeforeLoanLink, !origCat.isEmpty {
                        removed.category = origCat
                        removed.originalCategoryBeforeLoanLink = nil
                    }
                    doc.plan.trash.append(TrashItem(row: removed, removed: nowTs))
                    doc.deletedIds[removed.id] = nowTs
                } else {
                    doc.transactions[tIdx].paymentKey = nil
                    if let origCat = doc.transactions[tIdx].originalCategoryBeforeLoanLink, !origCat.isEmpty {
                        doc.transactions[tIdx].category = origCat
                        doc.transactions[tIdx].originalCategoryBeforeLoanLink = nil
                    }
                    doc.transactions[tIdx].updatedAt = nowTs
                }
            }
            return nil
        }
        if ok {
            Haptics.selection()
            showToast(deleteTransaction
                      ? "已撤销「\(targetLoanName)」提前结清并移除结清流水，后续计划与预留已恢复"
                      : "已撤销「\(targetLoanName)」提前结清（原实际流水和余额保留），后续计划与预留已恢复")
        }
        return ok
    }

    // MARK: - Navigation Helpers

    public func openAssetsFlow(destination: String? = nil) {
        flowDestination = destination
        selectedAssetsSegment = .flow
        selectedTab = .assets
    }

    public func jumpToLedgerDate(_ isoDate: String, accountId: String? = nil) {
        var filter = LedgerFilter(
            year: LedgerDate.year(of: isoDate),
            month: LedgerDate.month(of: isoDate),
            query: "",
            type: .expense,
            accountId: accountId,
            category: nil,
            sortOrder: ledgerFilter.sortOrder,
            ignorePeriod: true
        )
        filter.fromDate = isoDate
        filter.throughDate = isoDate
        ledgerFilter = filter
        selectedTab = .ledger
    }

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
        ledgerFilter.netCategory = category != nil
        selectedTab = .ledger
    }
}

public enum MacSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case home = "总览"
    case ledger = "明细"
    case assets = "资产"
    case budget = "预算"
    case distribution = "收入分配"
    case planning = "计划与对账"
    case books = "账本管理"
    case templates = "模板与周期"
    case sync = "同步与传输"
    case backups = "时光机备份"
    case theme = "主题与外观"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .home: return "chart.pie"
        case .ledger: return "list.bullet.rectangle.portrait"
        case .assets: return "creditcard"
        case .budget: return "gauge.with.dots.needle.33percent"
        case .distribution: return "arrow.triangle.branch"
        case .planning: return "calendar.badge.clock"
        case .books: return "books.vertical"
        case .templates: return "bolt.circle"
        case .sync: return "iphone.and.arrow.left.and.arrow.right"
        case .backups: return "clock.arrow.trianglehead.counterclockwise.rotate.90"
        case .theme: return "paintpalette"
        }
    }

    public static let primaryTabs: [MacSection] = [.home, .ledger, .assets, .budget, .distribution, .planning]
    public static let toolTabs: [MacSection] = [.templates, .books, .sync, .backups, .theme]
}


typealias MacAppState = AppState
extension AppState {
    func pickCustomWallpaperWithPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try applyWallpaperJPEG(WallpaperStore.prepareJPEG(Data(contentsOf:url)))
            showToast("已更新桌面背景")
        } catch { showToast("无法读取壁纸，请尝试其他图片", isError:true) }
    }
    public func moveHomeModule(_ id: HomeModuleID, by offset: Int) {
        guard let idx = homeModuleOrder.firstIndex(of: id) else { return }
        let target = idx + offset
        guard homeModuleOrder.indices.contains(target) else { return }
        homeModuleOrder.swapAt(idx, target)
    }

    public func stepPeriod(by delta: Int) {
        if selectedMonth == 0 {
            selectedYear += delta
        } else {
            let total = selectedYear * 12 + (selectedMonth - 1) + delta
            selectedYear = total / 12
            selectedMonth = (total % 12) + 1
            if selectedMonth <= 0 {
                selectedYear -= 1
                selectedMonth += 12
            }
        }
        syncPeriodToFilter()
    }

    // MARK: - Toast & Undo

    public func presentImportPanel() {
        let panel = NSOpenPanel()
        panel.title = "选择要导入的账本文件（JSON 或 Excel）"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        var types: [UTType] = [.json]
        if let xlsx = UTType(filenameExtension: "xlsx") { types.append(xlsx) }
        panel.allowedContentTypes = types

        if panel.runModal() == .OK, let url = panel.url {
            handleIncomingFileURL(url)
        }
    }

    public func exportJSONWithPanel() {
        let panel = NSSavePanel()
        panel.title = "导出 ledger.json 备份"
        panel.nameFieldStringValue = "ledger.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let data = try await exportJSONData()
                try data.write(to: url, options: .atomic)
                showToast("已导出到 \(url.lastPathComponent)")
            } catch {
                showToast("导出失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    public func exportXLSXWithPanel() {
        let panel = NSSavePanel()
        panel.title = "导出 Excel 明细"
        panel.message = "表格用于查看流水与分配，不含照片凭证、外币备注、完整规划和部分设置。换机或完整备份请导出 JSON（⇧⌘E）。"
        panel.nameFieldStringValue = "记账导出.xlsx"
        if let xlsx = UTType(filenameExtension: "xlsx") {
            panel.allowedContentTypes = [xlsx]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let data = try await exportXLSXData()
                try data.write(to: url, options: .atomic)
                showToast("已导出到 \(url.lastPathComponent)")
            } catch {
                showToast("导出失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    public func revealLedgerInFinder() {
        Task {
            await flushPendingSave()
            let url = await store.ledgerFileURL()
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

}
