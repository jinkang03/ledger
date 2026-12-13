import AppIntents
import Foundation

// MARK: - Dynamic Account & Category Entities (queried live from LedgerStore)

public struct AccountAppEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "账户"
    public static let defaultQuery = AccountEntityQuery()

    public let id: String
    public let name: String
    public let subtitle: String

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: subtitle.isEmpty ? nil : "\(subtitle)",
            image: .init(systemName: "creditcard.fill")
        )
    }

    public init(id: String, name: String, subtitle: String = "") {
        self.id = id
        self.name = name
        self.subtitle = subtitle
    }
}

public struct AccountEntityQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [AccountAppEntity] {
        let doc = try await LedgerStore.shared.load()
        let set = Set(identifiers)
        return doc.accounts
            .filter { set.contains($0.id) }
            .map { AccountAppEntity(id: $0.id, name: $0.name, subtitle: $0.tail.isEmpty ? $0.bank : "\($0.bank) · 尾号\($0.tail)") }
    }

    public func entities(matching string: String) async throws -> [AccountAppEntity] {
        let doc = try await LedgerStore.shared.load()
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return doc.activeAccounts
            .filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.bank.lowercased().contains(q) }
            .map { AccountAppEntity(id: $0.id, name: $0.name, subtitle: $0.tail.isEmpty ? $0.bank : "\($0.bank) · 尾号\($0.tail)") }
    }

    public func suggestedEntities() async throws -> [AccountAppEntity] {
        let doc = try await LedgerStore.shared.load()
        return doc.activeAccounts.map {
            AccountAppEntity(id: $0.id, name: $0.name, subtitle: $0.tail.isEmpty ? $0.bank : "\($0.bank) · 尾号\($0.tail)")
        }
    }
}

public struct ExpenseCategoryEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "支出分类"
    public static let defaultQuery = ExpenseCategoryEntityQuery()

    public let id: String
    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)")
    }

    public init(id: String) { self.id = id }
}

public struct ExpenseCategoryEntityQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [ExpenseCategoryEntity] {
        identifiers.map(ExpenseCategoryEntity.init(id:))
    }

    public func entities(matching string: String) async throws -> [ExpenseCategoryEntity] {
        let doc = try await LedgerStore.shared.load()
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return doc.expenseCategories
            .map(\.name)
            .filter { q.isEmpty || $0.lowercased().contains(q) }
            .map(ExpenseCategoryEntity.init(id:))
    }

    public func suggestedEntities() async throws -> [ExpenseCategoryEntity] {
        let doc = try await LedgerStore.shared.load()
        return doc.expenseCategories.map { ExpenseCategoryEntity(id: $0.name) }
    }
}

public struct IncomeCategoryEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "收入分类"
    public static let defaultQuery = IncomeCategoryEntityQuery()

    public let id: String
    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)")
    }

    public init(id: String) { self.id = id }
}

public struct IncomeCategoryEntityQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [IncomeCategoryEntity] {
        identifiers.map(IncomeCategoryEntity.init(id:))
    }

    public func entities(matching string: String) async throws -> [IncomeCategoryEntity] {
        let doc = try await LedgerStore.shared.load()
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return doc.incomeCategories
            .filter { q.isEmpty || $0.lowercased().contains(q) }
            .map(IncomeCategoryEntity.init(id:))
    }

    public func suggestedEntities() async throws -> [IncomeCategoryEntity] {
        let doc = try await LedgerStore.shared.load()
        return doc.incomeCategories.map(IncomeCategoryEntity.init(id:))
    }
}

// MARK: - Record Expense Intent

public struct RecordExpenseIntent: AppIntent {
    public static let title: LocalizedStringResource = "记一笔支出"
    public static let description = IntentDescription("快速向本地账本记录一笔支出，可直接从列表选择真实账户与分类。")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "金额（元）")
    public var amount: Double

    @Parameter(title: "支出分类")
    public var category: ExpenseCategoryEntity?

    @Parameter(title: "支出账户（留空用上次账户）")
    public var account: AccountAppEntity?

    @Parameter(title: "备注")
    public var note: String?

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount.isFinite, amount > 0 else {
            return .result(dialog: "金额必须大于 0。")
        }
        let store = LedgerStore.shared
        var doc = try await store.load()
        let resolvedAccount = resolveOrCreateAccount(entity: account, in: &doc)
        let cat = category?.id ?? doc.expenseCategories.first?.name ?? "其他"

        let tx = Transaction(
            date: LedgerDate.todayISO(),
            type: .expense,
            category: cat,
            accountId: resolvedAccount.id,
            amount: MoneyMath.round2(amount),
            note: note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            include: true
        )
        doc.transactions.append(tx)
        if !doc.expenseCategories.contains(where: { $0.name == cat }) {
            doc.expenseCategories.append(ExpenseCategory(name: cat, budget: 0))
        }
        try await store.save(doc)
        return .result(dialog: "已记支出 \(MoneyMath.format(tx.amount))（\(cat) · \(resolvedAccount.name)）。")
    }
}

// MARK: - Record Income Intent

public struct RecordIncomeIntent: AppIntent {
    public static let title: LocalizedStringResource = "记一笔收入"
    public static let description = IntentDescription("快速向本地账本记录一笔收入。")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "金额（元）")
    public var amount: Double

    @Parameter(title: "收入分类")
    public var category: IncomeCategoryEntity?

    @Parameter(title: "入账账户（留空用上次账户）")
    public var account: AccountAppEntity?

    @Parameter(title: "备注")
    public var note: String?

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount.isFinite, amount > 0 else {
            return .result(dialog: "金额必须大于 0。")
        }
        let store = LedgerStore.shared
        var doc = try await store.load()
        let resolvedAccount = resolveOrCreateAccount(entity: account, in: &doc)
        let cat = category?.id ?? doc.incomeCategories.first ?? "其他收入"

        let tx = Transaction(
            date: LedgerDate.todayISO(),
            type: .income,
            category: cat,
            accountId: resolvedAccount.id,
            amount: MoneyMath.round2(amount),
            note: note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            include: true
        )
        doc.transactions.append(tx)
        if !doc.incomeCategories.contains(cat) {
            doc.incomeCategories.append(cat)
        }
        try await store.save(doc)
        return .result(dialog: "已记收入 \(MoneyMath.format(tx.amount))（\(cat) · \(resolvedAccount.name)）。")
    }
}

// MARK: - Record Transfer Intent

public struct RecordTransferIntent: AppIntent {
    public static let title: LocalizedStringResource = "记一笔转账"
    public static let description = IntentDescription("在两个账户间划转资金，不虚增当月收支。")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "金额（元）")
    public var amount: Double

    @Parameter(title: "转出账户")
    public var fromAccount: AccountAppEntity

    @Parameter(title: "转入账户")
    public var toAccount: AccountAppEntity

    @Parameter(title: "备注")
    public var note: String?

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount.isFinite, amount > 0 else {
            return .result(dialog: "金额必须大于 0。")
        }
        guard fromAccount.id != toAccount.id else {
            return .result(dialog: "转出账户和转入账户不能相同。")
        }
        let store = LedgerStore.shared
        var doc = try await store.load()
        let fromAcc = resolveOrCreateAccount(entity: fromAccount, in: &doc)
        let toAcc = resolveOrCreateAccount(entity: toAccount, in: &doc)

        let tx = Transaction(
            date: LedgerDate.todayISO(),
            type: .transfer,
            category: "账户转账",
            accountId: fromAcc.id,
            toAccountId: toAcc.id,
            amount: MoneyMath.round2(amount),
            note: note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            include: true
        )
        doc.transactions.append(tx)
        try await store.save(doc)
        return .result(dialog: "已记转账 \(MoneyMath.format(tx.amount))（\(fromAcc.name) → \(toAcc.name)）。")
    }
}

// MARK: - Check Monthly Summary Intent

public struct CheckMonthlySummaryIntent: AppIntent {
    public static let title: LocalizedStringResource = "查看本月收支与预算"
    public static let description = IntentDescription("播报本月总收入、总支出、结余与剩余日均预算。")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = LedgerStore.shared
        let doc = try await store.load()
        let now = Date()
        let y = Calendar.current.component(.year, from: now)
        let m = Calendar.current.component(.month, from: now)
        let summary = LedgerCalculator.periodSummary(year: y, month: m, in: doc)
        let budget = LedgerCalculator.budgetOverview(year: y, month: m, in: doc, now: now)

        var text = "\(m)月收入 \(MoneyMath.format(summary.income))，支出 \(MoneyMath.format(summary.expense))，结余 \(MoneyMath.format(summary.balance))。"
        if let daily = budget.dailyAllowance, let days = budget.daysRemaining {
            text += "本月余 \(days) 天，日均可用预算 \(MoneyMath.format(daily))。"
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - App Shortcuts Provider

public struct LedgerAppShortcuts: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RecordExpenseIntent(),
            phrases: [
                "用\(.applicationName)记一笔支出",
                "在\(.applicationName)里记支出"
            ],
            shortTitle: "记支出",
            systemImageName: "minus.circle.fill"
        )
        AppShortcut(
            intent: RecordIncomeIntent(),
            phrases: [
                "用\(.applicationName)记一笔收入",
                "在\(.applicationName)里记收入"
            ],
            shortTitle: "记收入",
            systemImageName: "plus.circle.fill"
        )
        AppShortcut(
            intent: CheckMonthlySummaryIntent(),
            phrases: [
                "查一下\(.applicationName)本月结余",
                "\(.applicationName)本月花了多少"
            ],
            shortTitle: "查本月结余",
            systemImageName: "chart.pie.fill"
        )
    }
}

private func resolveOrCreateAccount(entity: AccountAppEntity?, in doc: inout LedgerDocument) -> Account {
    if let entity, let found = doc.accounts.first(where: { $0.id == entity.id }) {
        return found
    }
    if let lastId = UserDefaults.standard.string(forKey: "ledger.pref.lastAccountId"),
       let last = doc.activeAccounts.first(where: { $0.id == lastId }) {
        return last
    }
    if let first = doc.activeAccounts.first {
        return first
    }
    let fallback = Account(name: "默认账户", tint: "#007aff")
    doc.accounts.append(fallback)
    return fallback
}
