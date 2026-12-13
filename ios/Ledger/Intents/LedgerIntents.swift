import AppIntents
import Foundation
import SwiftUI

// MARK: - Cross-Entry Quick Route Coordinator (Intents, URL Scheme & Home Screen Quick Actions)

public enum AppQuickRoute: Equatable, Sendable {
    case quickEntry(TransactionType)
    case budget
    case reimbursePending
    case assets
}

@MainActor
@Observable
public final class QuickActionRouter {
    public static let shared = QuickActionRouter()
    public var pendingRoute: AppQuickRoute?

    private init() {}

    public func enqueue(_ route: AppQuickRoute) {
        pendingRoute = route
    }

    public func consume() -> AppQuickRoute? {
        let route = pendingRoute
        pendingRoute = nil
        return route
    }

    @discardableResult
    public func handleURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "jizhang" else { return false }
        let host = (url.host ?? "").lowercased()
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let typeParam = comps?.queryItems?.first(where: { $0.name.lowercased() == "type" })?.value?.lowercased()

        switch host {
        case "add", "entry", "quick", "record":
            switch typeParam {
            case "income": enqueue(.quickEntry(.income))
            case "transfer": enqueue(.quickEntry(.transfer))
            default: enqueue(.quickEntry(.expense))
            }
            return true
        case "expense":
            enqueue(.quickEntry(.expense))
            return true
        case "income":
            enqueue(.quickEntry(.income))
            return true
        case "transfer":
            enqueue(.quickEntry(.transfer))
            return true
        case "budget":
            enqueue(.budget)
            return true
        case "reimburse", "pending":
            enqueue(.reimbursePending)
            return true
        case "assets", "accounts":
            enqueue(.assets)
            return true
        default:
            enqueue(.quickEntry(.expense))
            return true
        }
    }

    @discardableResult
    public func handleShortcutType(_ type: String) -> Bool {
        switch type {
        case "local.jizhang.quick.expense":
            enqueue(.quickEntry(.expense))
            return true
        case "local.jizhang.quick.income":
            enqueue(.quickEntry(.income))
            return true
        case "local.jizhang.quick.transfer":
            enqueue(.quickEntry(.transfer))
            return true
        case "local.jizhang.quick.reimburse":
            enqueue(.reimbursePending)
            return true
        default:
            return false
        }
    }
}

// MARK: - AppEnum for Quick Entry Mode

public enum QuickEntryModeAppEnum: String, AppEnum {
    case expense
    case income
    case transfer

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "记账类型"

    public static let caseDisplayRepresentations: [QuickEntryModeAppEnum: DisplayRepresentation] = [
        .expense: DisplayRepresentation(title: "记支出", image: .init(systemName: "minus.circle.fill")),
        .income: DisplayRepresentation(title: "记收入", image: .init(systemName: "plus.circle.fill")),
        .transfer: DisplayRepresentation(title: "记转账", image: .init(systemName: "arrow.left.arrow.right.circle.fill"))
    ]

    public var transactionType: TransactionType {
        switch self {
        case .expense: return .expense
        case .income: return .income
        case .transfer: return .transfer
        }
    }
}

// MARK: - Dynamic Account, Category & Template Entities (live from LedgerStore)

public struct AccountAppEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "账户"
    public static let defaultQuery = AccountEntityQuery()

    public let id: String
    public let name: String
    public let subtitle: String
    public let isCredit: Bool

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: subtitle.isEmpty ? nil : "\(subtitle)",
            image: .init(systemName: isCredit ? "creditcard.fill" : "building.columns.fill")
        )
    }

    public init(id: String, name: String, subtitle: String = "", isCredit: Bool = false) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.isCredit = isCredit
    }
}

public struct AccountEntityQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [AccountAppEntity] {
        let doc = try await LedgerStore.shared.load()
        let set = Set(identifiers)
        var results = doc.accounts
            .filter { set.contains($0.id) }
            .map { makeAccountEntity($0, in: doc) }
        if set.contains("__default__") && results.isEmpty {
            results.append(AccountAppEntity(id: "__default__", name: "默认账户", subtitle: "将自动创建"))
        }
        return results
    }

    public func entities(matching string: String) async throws -> [AccountAppEntity] {
        let doc = try await LedgerStore.shared.load()
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ordered = orderedActiveAccounts(in: doc)
        let filtered = ordered
            .filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.bank.lowercased().contains(q) || $0.tail.contains(q) }
            .map { makeAccountEntity($0, in: doc) }
        if filtered.isEmpty && ordered.isEmpty {
            return [AccountAppEntity(id: "__default__", name: "默认账户", subtitle: "将自动创建")]
        }
        return filtered
    }

    public func suggestedEntities() async throws -> [AccountAppEntity] {
        let doc = try await LedgerStore.shared.load()
        let ordered = orderedActiveAccounts(in: doc)
        if ordered.isEmpty {
            return [AccountAppEntity(id: "__default__", name: "默认账户", subtitle: "将自动创建")]
        }
        return ordered.map { makeAccountEntity($0, in: doc) }
    }
}

public struct ExpenseCategoryEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "支出分类"
    public static let defaultQuery = ExpenseCategoryEntityQuery()

    public let id: String
    public let iconName: String

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(id)",
            image: .init(systemName: iconName)
        )
    }

    public init(id: String, iconName: String = "tag.fill") {
        self.id = id
        self.iconName = iconName
    }
}

public struct ExpenseCategoryEntityQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [ExpenseCategoryEntity] {
        let doc = try await LedgerStore.shared.load()
        return identifiers.map { name in
            let icon = CategoryVisuals.resolve(category: name, type: .expense, customStyles: doc.categoryStyles).icon
            return ExpenseCategoryEntity(id: name, iconName: icon)
        }
    }

    public func entities(matching string: String) async throws -> [ExpenseCategoryEntity] {
        let doc = try await LedgerStore.shared.load()
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let frequent = LedgerCalculator.frequentCategories(for: .expense, in: doc)
        return frequent
            .filter { q.isEmpty || $0.lowercased().contains(q) }
            .map { name in
                let icon = CategoryVisuals.resolve(category: name, type: .expense, customStyles: doc.categoryStyles).icon
                return ExpenseCategoryEntity(id: name, iconName: icon)
            }
    }

    public func suggestedEntities() async throws -> [ExpenseCategoryEntity] {
        let doc = try await LedgerStore.shared.load()
        let frequent = LedgerCalculator.frequentCategories(for: .expense, in: doc)
        let list = frequent.isEmpty ? LedgerDocument.defaultExpenseCategories.map(\.name) : frequent
        return list.map { name in
            let icon = CategoryVisuals.resolve(category: name, type: .expense, customStyles: doc.categoryStyles).icon
            return ExpenseCategoryEntity(id: name, iconName: icon)
        }
    }
}

public struct IncomeCategoryEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "收入分类"
    public static let defaultQuery = IncomeCategoryEntityQuery()

    public let id: String
    public let iconName: String

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(id)",
            image: .init(systemName: iconName)
        )
    }

    public init(id: String, iconName: String = "banknote.fill") {
        self.id = id
        self.iconName = iconName
    }
}

public struct IncomeCategoryEntityQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [IncomeCategoryEntity] {
        let doc = try await LedgerStore.shared.load()
        return identifiers.map { name in
            let icon = CategoryVisuals.resolve(category: name, type: .income, customStyles: doc.categoryStyles).icon
            return IncomeCategoryEntity(id: name, iconName: icon)
        }
    }

    public func entities(matching string: String) async throws -> [IncomeCategoryEntity] {
        let doc = try await LedgerStore.shared.load()
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let frequent = LedgerCalculator.frequentCategories(for: .income, in: doc)
        return frequent
            .filter { q.isEmpty || $0.lowercased().contains(q) }
            .map { name in
                let icon = CategoryVisuals.resolve(category: name, type: .income, customStyles: doc.categoryStyles).icon
                return IncomeCategoryEntity(id: name, iconName: icon)
            }
    }

    public func suggestedEntities() async throws -> [IncomeCategoryEntity] {
        let doc = try await LedgerStore.shared.load()
        let frequent = LedgerCalculator.frequentCategories(for: .income, in: doc)
        let list = frequent.isEmpty ? LedgerDocument.defaultIncomeCategories : frequent
        return list.map { name in
            let icon = CategoryVisuals.resolve(category: name, type: .income, customStyles: doc.categoryStyles).icon
            return IncomeCategoryEntity(id: name, iconName: icon)
        }
    }
}

public struct TemplateAppEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "记账模板"
    public static let defaultQuery = TemplateEntityQuery()

    public let id: String
    public let title: String
    public let subtitle: String
    public let iconName: String

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)",
            subtitle: subtitle.isEmpty ? nil : "\(subtitle)",
            image: .init(systemName: iconName)
        )
    }

    public init(id: String, title: String, subtitle: String, iconName: String) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
    }
}

public struct TemplateEntityQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [TemplateAppEntity] {
        let doc = try await LedgerStore.shared.load()
        let set = Set(identifiers)
        return doc.templates
            .filter { set.contains($0.id) }
            .map { makeTemplateEntity($0, in: doc) }
    }

    public func entities(matching string: String) async throws -> [TemplateAppEntity] {
        let doc = try await LedgerStore.shared.load()
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return doc.templates
            .filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.category.lowercased().contains(q) }
            .map { makeTemplateEntity($0, in: doc) }
    }

    public func suggestedEntities() async throws -> [TemplateAppEntity] {
        let doc = try await LedgerStore.shared.load()
        return doc.templates.map { makeTemplateEntity($0, in: doc) }
    }
}

// MARK: - 1. Open Instant Quick Entry (0.3s direct jump to full in-app sheet)

public struct OpenQuickEntryIntent: AppIntent {
    public static let title: LocalizedStringResource = "打开快速记账"
    public static let description = IntentDescription("立即打开「记账」并直达一屏记账面板，支持算式键盘、全部真实分类/账户、备注与待报销。")
    public static let openAppWhenRun: Bool = true

    @Parameter(title: "默认类型", default: .expense)
    public var mode: QuickEntryModeAppEnum

    public static var parameterSummary: some ParameterSummary {
        Summary("打开记一笔（\(\.$mode)）")
    }

    public init() {}

    public func perform() async throws -> some IntentResult {
        let targetType = mode.transactionType
        await MainActor.run {
            QuickActionRouter.shared.enqueue(.quickEntry(targetType))
        }
        return .result()
    }
}

// MARK: - 2. Interactive Record Expense Intent (Full Guided Prompts + Visual Receipt)

public struct RecordExpenseIntent: AppIntent {
    public static let title: LocalizedStringResource = "记一笔支出"
    public static let description = IntentDescription("依次选择金额、真实支出分类与付款账户，直接记录到本地账本并展示结果卡片。")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "金额（元）", requestValueDialog: IntentDialog("花了多少钱（元）？"))
    public var amount: Double

    @Parameter(title: "支出分类", requestValueDialog: IntentDialog("选择支出分类"))
    public var category: ExpenseCategoryEntity

    @Parameter(title: "付款账户", requestValueDialog: IntentDialog("选择付款账户"))
    public var account: AccountAppEntity

    @Parameter(title: "备注", requestValueDialog: IntentDialog("添加备注（可选）"))
    public var note: String?

    @Parameter(title: "标记待报销", default: false)
    public var isPendingReimburse: Bool

    @Parameter(title: "日期")
    public var date: Date?

    public static var parameterSummary: some ParameterSummary {
        Summary("记支出 \(\.$amount) 元 · \(\.$category) · \(\.$account)") {
            \.$note
            \.$isPendingReimburse
            \.$date
        }
    }

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        guard amount.isFinite, amount > 0 else {
            return .result(
                dialog: "金额必须大于 0。",
                view: IntentMessageSnippetView(icon: "exclamationmark.triangle.fill", tintHex: "#ff9f0a", title: "金额无效", subtitle: "请输入大于 0 的数字")
            )
        }
        let store = LedgerStore.shared
        var doc = try await store.load()
        let resolvedAccount = resolveOrCreateAccount(entity: account, in: &doc)
        let cat = category.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (doc.expenseCategories.first?.name ?? "其他")
            : category.id
        let txDate = date.map { LedgerDate.isoString(from: $0) } ?? LedgerDate.todayISO()
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let tx = Transaction(
            date: txDate,
            type: .expense,
            category: cat,
            accountId: resolvedAccount.id,
            amount: MoneyMath.round2(amount),
            note: trimmedNote,
            include: true,
            reimburseStatus: isPendingReimburse ? .pending : nil
        )
        doc.transactions.append(tx)
        if !doc.expenseCategories.contains(where: { $0.name == cat }) {
            doc.expenseCategories.append(ExpenseCategory(name: cat, budget: 0))
        }
        try await store.save(doc)
        UserDefaults.standard.set(resolvedAccount.id, forKey: "ledger.pref.lastAccountId")

        let vis = CategoryVisuals.resolve(category: cat, type: .expense, customStyles: doc.categoryStyles)
        let newBal = LedgerCalculator.accountBalance(for: resolvedAccount.id, in: doc)
        let now = Date()
        let y = Calendar.current.component(.year, from: now)
        let m = Calendar.current.component(.month, from: now)
        let budget = LedgerCalculator.budgetOverview(year: y, month: m, in: doc, now: now)
        let reimbTag = isPendingReimburse ? " · 待报销" : ""

        let snippet = IntentTransactionSnippetView(
            badge: "已记支出\(reimbTag)",
            categoryTitle: cat,
            accountSubtitle: "\(resolvedAccount.name) · 当前余额 \(MoneyMath.format(newBal))",
            noteText: trimmedNote,
            amountText: "−\(MoneyMath.format(tx.amount))",
            iconName: vis.icon,
            tintHex: vis.hex,
            isExpense: true,
            budgetFooter: budget.totalBudget > 0
                ? "本月已花 \(MoneyMath.format(budget.totalSpent)) / 预算 \(MoneyMath.format(budget.totalBudget))" + (budget.dailyAllowance.map { " · 日均余 \(MoneyMath.format($0))" } ?? "")
                : nil
        )
        return .result(
            dialog: "已记支出 \(MoneyMath.format(tx.amount))（\(cat) · \(resolvedAccount.name)\(reimbTag)）。",
            view: snippet
        )
    }
}

// MARK: - 3. Interactive Record Income Intent (Full Guided Prompts + Visual Receipt)

public struct RecordIncomeIntent: AppIntent {
    public static let title: LocalizedStringResource = "记一笔收入"
    public static let description = IntentDescription("依次选择金额、真实收入分类与入账账户，直接记录到本地账本。")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "金额（元）", requestValueDialog: IntentDialog("收入多少钱（元）？"))
    public var amount: Double

    @Parameter(title: "收入分类", requestValueDialog: IntentDialog("选择收入分类"))
    public var category: IncomeCategoryEntity

    @Parameter(title: "入账账户", requestValueDialog: IntentDialog("选择入账账户"))
    public var account: AccountAppEntity

    @Parameter(title: "备注", requestValueDialog: IntentDialog("添加备注（可选）"))
    public var note: String?

    @Parameter(title: "日期")
    public var date: Date?

    public static var parameterSummary: some ParameterSummary {
        Summary("记收入 \(\.$amount) 元 · \(\.$category) · \(\.$account)") {
            \.$note
            \.$date
        }
    }

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        guard amount.isFinite, amount > 0 else {
            return .result(
                dialog: "金额必须大于 0。",
                view: IntentMessageSnippetView(icon: "exclamationmark.triangle.fill", tintHex: "#ff9f0a", title: "金额无效", subtitle: "请输入大于 0 的数字")
            )
        }
        let store = LedgerStore.shared
        var doc = try await store.load()
        let resolvedAccount = resolveOrCreateAccount(entity: account, in: &doc)
        let cat = category.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (doc.incomeCategories.first ?? "其他收入")
            : category.id
        let txDate = date.map { LedgerDate.isoString(from: $0) } ?? LedgerDate.todayISO()
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let tx = Transaction(
            date: txDate,
            type: .income,
            category: cat,
            accountId: resolvedAccount.id,
            amount: MoneyMath.round2(amount),
            note: trimmedNote,
            include: true
        )
        doc.transactions.append(tx)
        if !doc.incomeCategories.contains(cat) {
            doc.incomeCategories.append(cat)
        }
        try await store.save(doc)
        UserDefaults.standard.set(resolvedAccount.id, forKey: "ledger.pref.lastAccountId")

        let vis = CategoryVisuals.resolve(category: cat, type: .income, customStyles: doc.categoryStyles)
        let newBal = LedgerCalculator.accountBalance(for: resolvedAccount.id, in: doc)
        let nw = LedgerCalculator.netWorth(in: doc)

        let snippet = IntentTransactionSnippetView(
            badge: "已记收入",
            categoryTitle: cat,
            accountSubtitle: "\(resolvedAccount.name) · 当前余额 \(MoneyMath.format(newBal))",
            noteText: trimmedNote,
            amountText: "+\(MoneyMath.format(tx.amount))",
            iconName: vis.icon,
            tintHex: vis.hex,
            isExpense: false,
            budgetFooter: "当前全账本总净资产 \(MoneyMath.format(nw))"
        )
        return .result(
            dialog: "已记收入 \(MoneyMath.format(tx.amount))（\(cat) · \(resolvedAccount.name)）。",
            view: snippet
        )
    }
}

// MARK: - 4. Interactive Record Transfer Intent

public struct RecordTransferIntent: AppIntent {
    public static let title: LocalizedStringResource = "记一笔转账"
    public static let description = IntentDescription("在两个真实账户间划转资金，不虚增当月收支。")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "金额（元）", requestValueDialog: IntentDialog("转账多少钱（元）？"))
    public var amount: Double

    @Parameter(title: "转出账户", requestValueDialog: IntentDialog("选择转出账户"))
    public var fromAccount: AccountAppEntity

    @Parameter(title: "转入账户", requestValueDialog: IntentDialog("选择转入账户"))
    public var toAccount: AccountAppEntity

    @Parameter(title: "备注", requestValueDialog: IntentDialog("添加备注（可选）"))
    public var note: String?

    @Parameter(title: "日期")
    public var date: Date?

    public static var parameterSummary: some ParameterSummary {
        Summary("转账 \(\.$amount) 元：\(\.$fromAccount) → \(\.$toAccount)") {
            \.$note
            \.$date
        }
    }

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        guard amount.isFinite, amount > 0 else {
            return .result(
                dialog: "金额必须大于 0。",
                view: IntentMessageSnippetView(icon: "exclamationmark.triangle.fill", tintHex: "#ff9f0a", title: "金额无效", subtitle: "请输入大于 0 的数字")
            )
        }
        guard fromAccount.id != toAccount.id else {
            return .result(
                dialog: "转出账户和转入账户不能相同。",
                view: IntentMessageSnippetView(icon: "exclamationmark.triangle.fill", tintHex: "#ff9f0a", title: "账户相同", subtitle: "请选择两个不同的账户")
            )
        }
        let store = LedgerStore.shared
        var doc = try await store.load()
        let fromAcc = resolveOrCreateAccount(entity: fromAccount, in: &doc)
        let toAcc = resolveOrCreateAccount(entity: toAccount, in: &doc)
        let txDate = date.map { LedgerDate.isoString(from: $0) } ?? LedgerDate.todayISO()
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let tx = Transaction(
            date: txDate,
            type: .transfer,
            category: "账户转账",
            accountId: fromAcc.id,
            toAccountId: toAcc.id,
            amount: MoneyMath.round2(amount),
            note: trimmedNote,
            include: true
        )
        doc.transactions.append(tx)
        try await store.save(doc)

        let fromBal = LedgerCalculator.accountBalance(for: fromAcc.id, in: doc)
        let toBal = LedgerCalculator.accountBalance(for: toAcc.id, in: doc)

        let snippet = IntentTransactionSnippetView(
            badge: "已记转账",
            categoryTitle: "\(fromAcc.name) → \(toAcc.name)",
            accountSubtitle: "\(fromAcc.name) 余额 \(MoneyMath.format(fromBal)) · \(toAcc.name) 余额 \(MoneyMath.format(toBal))",
            noteText: trimmedNote,
            amountText: MoneyMath.format(tx.amount),
            iconName: "arrow.left.arrow.right.circle.fill",
            tintHex: "#5e5ce6",
            isExpense: false,
            budgetFooter: "内部划转不计入当月收支统计"
        )
        return .result(
            dialog: "已记转账 \(MoneyMath.format(tx.amount))（\(fromAcc.name) → \(toAcc.name)）。",
            view: snippet
        )
    }
}

// MARK: - 5. One-Tap Record From Saved Template Intent

public struct RecordFromTemplateIntent: AppIntent {
    public static let title: LocalizedStringResource = "用常用模板记账"
    public static let description = IntentDescription("从你保存的常用记账模板中点选一项一键入账，支持临时覆盖金额。")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "常用模板", requestValueDialog: IntentDialog("选择要入账的模板"))
    public var template: TemplateAppEntity

    @Parameter(title: "金额（留空用模板默认金额）")
    public var overrideAmount: Double?

    public static var parameterSummary: some ParameterSummary {
        Summary("按模板「\(\.$template)」入账") {
            \.$overrideAmount
        }
    }

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let store = LedgerStore.shared
        var doc = try await store.load()
        guard let tpl = doc.templates.first(where: { $0.id == template.id }) else {
            return .result(
                dialog: "未找到该模板，请先在「记账 → 设置 → 模板与固定账单」中添加常用模板。",
                view: IntentMessageSnippetView(icon: "star.slash.fill", tintHex: "#ff9f0a", title: "未找到模板", subtitle: "请在 App 内先保存常用模板")
            )
        }

        let resolvedAmount: Double
        if let custom = overrideAmount, custom > 0 {
            resolvedAmount = MoneyMath.round2(custom)
        } else if let tplAmt = tpl.amount, tplAmt > 0 {
            resolvedAmount = MoneyMath.round2(tplAmt)
        } else {
            let asked = try await $overrideAmount.requestValue("请输入「\(tpl.title)」金额（元）")
            guard asked > 0 else {
                return .result(
                    dialog: "金额必须大于 0。",
                    view: IntentMessageSnippetView(icon: "exclamationmark.triangle.fill", tintHex: "#ff9f0a", title: "金额无效", subtitle: "请输入大于 0 的数字")
                )
            }
            resolvedAmount = MoneyMath.round2(asked)
        }

        let acc = doc.account(by: tpl.accountId) ?? doc.activeAccounts.first ?? Account(name: "默认账户", tint: "#007aff")
        if !doc.accounts.contains(where: { $0.id == acc.id }) {
            doc.accounts.append(acc)
        }

        let tx = Transaction(
            date: LedgerDate.todayISO(),
            type: tpl.type,
            category: tpl.category,
            accountId: acc.id,
            toAccountId: tpl.type == .transfer ? tpl.toAccountId : nil,
            amount: resolvedAmount,
            note: tpl.note.isEmpty ? tpl.title : tpl.note,
            include: true
        )
        doc.transactions.append(tx)
        try await store.save(doc)

        let vis = CategoryVisuals.resolve(category: tx.category, type: tx.type, customStyles: doc.categoryStyles)
        let newBal = LedgerCalculator.accountBalance(for: acc.id, in: doc)
        let prefix = tx.type == .income ? "+" : (tx.type == .expense ? "−" : "")

        let snippet = IntentTransactionSnippetView(
            badge: "模板已入账 · \(tpl.title)",
            categoryTitle: tx.category,
            accountSubtitle: "\(acc.name) · 当前余额 \(MoneyMath.format(newBal))",
            noteText: tx.note,
            amountText: "\(prefix)\(MoneyMath.format(tx.amount))",
            iconName: vis.icon,
            tintHex: vis.hex,
            isExpense: tx.type == .expense,
            budgetFooter: nil
        )
        return .result(
            dialog: "已按模板「\(tpl.title)」记下 \(MoneyMath.format(tx.amount))。",
            view: snippet
        )
    }
}

// MARK: - 6. Check Monthly Summary Intent (Visual Dashboard Card)

public struct CheckMonthlySummaryIntent: AppIntent {
    public static let title: LocalizedStringResource = "查看本月收支与预算"
    public static let description = IntentDescription("以原生卡片展示本月收入、支出、结余、储蓄率、预算进度与待报销总额。")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let store = LedgerStore.shared
        let doc = try await store.load()
        let now = Date()
        let y = Calendar.current.component(.year, from: now)
        let m = Calendar.current.component(.month, from: now)
        let summary = LedgerCalculator.periodSummary(year: y, month: m, in: doc)
        let budget = LedgerCalculator.budgetOverview(year: y, month: m, in: doc, now: now)
        let pending = LedgerCalculator.pendingReimbursements(in: doc)
        let netWorth = LedgerCalculator.netWorth(in: doc)

        var text = "\(m)月收入 \(MoneyMath.format(summary.income))，支出 \(MoneyMath.format(summary.expense))，结余 \(MoneyMath.format(summary.balance))。"
        if let daily = budget.dailyAllowance, let days = budget.daysRemaining {
            text += "本月余 \(days) 天，日均可用预算 \(MoneyMath.format(daily))。"
        }
        if pending.count > 0 {
            text += "另有待报销 \(pending.count) 笔共 \(MoneyMath.format(pending.total))。"
        }

        let card = IntentMonthlySummarySnippetView(
            monthLabel: "\(String(y))年\(m)月",
            income: summary.income,
            expense: summary.expense,
            balance: summary.balance,
            savingsRate: summary.savingsRate,
            netWorth: netWorth,
            totalBudget: budget.totalBudget,
            budgetSpent: budget.totalSpent,
            budgetRatio: budget.ratio,
            dailyAllowance: budget.dailyAllowance,
            daysRemaining: budget.daysRemaining,
            pendingReimburseCount: pending.count,
            pendingReimburseTotal: pending.total
        )
        return .result(dialog: IntentDialog(stringLiteral: text), view: card)
    }
}

// MARK: - App Shortcuts Provider (Appears in Shortcuts, Spotlight & Shortcuts Widget)

public struct LedgerAppShortcuts: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenQuickEntryIntent(),
            phrases: [
                "打开\(.applicationName)快速记账",
                "用\(.applicationName)打开记一笔"
            ],
            shortTitle: "打开记一笔",
            systemImageName: "bolt.circle.fill"
        )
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
            intent: RecordTransferIntent(),
            phrases: [
                "用\(.applicationName)记一笔转账",
                "在\(.applicationName)里记转账"
            ],
            shortTitle: "记转账",
            systemImageName: "arrow.left.arrow.right.circle.fill"
        )
        AppShortcut(
            intent: RecordFromTemplateIntent(),
            phrases: [
                "用\(.applicationName)模板记账",
                "在\(.applicationName)里按模板入账"
            ],
            shortTitle: "模板记账",
            systemImageName: "star.circle.fill"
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

// MARK: - Visual Snippet Views (Pure Value SwiftUI for Shortcuts Banner Cards)

private struct IntentTransactionSnippetView: View {
    let badge: String
    let categoryTitle: String
    let accountSubtitle: String
    let noteText: String
    let amountText: String
    let iconName: String
    let tintHex: String
    let isExpense: Bool
    let budgetFooter: String?

    var body: some View {
        let tint = Color(hex: tintHex)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(tint.opacity(0.18)).frame(width: 44, height: 44)
                    Image(systemName: iconName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(tint)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(tint)
                    Text(categoryTitle)
                        .font(.headline.weight(.bold))
                        .lineLimit(1)
                    Text(accountSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Text(amountText)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isExpense ? AppTheme.expenseColor : (amountText.hasPrefix("+") ? AppTheme.incomeColor : AppTheme.transferColor))
            }

            if !noteText.isEmpty {
                Text("备注：\(noteText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if let budgetFooter {
                Divider()
                Text(budgetFooter)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
    }
}

private struct IntentMonthlySummarySnippetView: View {
    let monthLabel: String
    let income: Double
    let expense: Double
    let balance: Double
    let savingsRate: Double?
    let netWorth: Double
    let totalBudget: Double
    let budgetSpent: Double
    let budgetRatio: Double
    let dailyAllowance: Double?
    let daysRemaining: Int?
    let pendingReimburseCount: Int
    let pendingReimburseTotal: Double

    var body: some View {
        let isOver = balance < 0
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(monthLabel) · \(isOver ? "本期超支" : "本期结余")")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(MoneyMath.format(abs(balance)))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isOver ? AppTheme.expenseColor : AppTheme.incomeColor)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    if let rate = savingsRate {
                        Text(String(format: "储蓄率 %.0f%%", rate))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.incomeColor)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(AppTheme.incomeColor.opacity(0.14), in: Capsule())
                    }
                    Text("净资产 \(MoneyMath.format(netWorth))")
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("收入").font(.caption2).foregroundStyle(.secondary)
                    Text(MoneyMath.format(income))
                        .font(.subheadline.weight(.bold)).monospacedDigit()
                        .foregroundStyle(AppTheme.incomeColor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text("支出").font(.caption2).foregroundStyle(.secondary)
                    Text(MoneyMath.format(expense))
                        .font(.subheadline.weight(.bold)).monospacedDigit()
                        .foregroundStyle(AppTheme.expenseColor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if totalBudget > 0 {
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("预算已用 \(Int((budgetRatio * 100).rounded()))%")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(budgetRatio >= 1 ? AppTheme.expenseColor : .primary)
                        Spacer()
                        if let daily = dailyAllowance, let days = daysRemaining {
                            Text("余\(days)天 · 日均 \(MoneyMath.format(daily))")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.10))
                            Capsule()
                                .fill(budgetRatio >= 1 ? AppTheme.expenseColor : (budgetRatio >= 0.8 ? AppTheme.warningColor : Color.accentColor))
                                .frame(width: geo.size.width * min(max(budgetRatio, 0), 1))
                        }
                    }
                    .frame(height: 6)
                }
            }

            if pendingReimburseCount > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "clock.badge.exclamationmark.fill").foregroundStyle(.orange)
                    Text("待报销 \(pendingReimburseCount) 笔 · 共 \(MoneyMath.format(pendingReimburseTotal))")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(.orange)
            }
        }
        .padding(16)
    }
}

private struct IntentMessageSnippetView: View {
    let icon: String
    let tintHex: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Color(hex: tintHex))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
    }
}

// MARK: - Private Entity Helpers

private func orderedActiveAccounts(in doc: LedgerDocument) -> [Account] {
    let active = doc.activeAccounts
    guard let lastId = UserDefaults.standard.string(forKey: "ledger.pref.lastAccountId"),
          !lastId.isEmpty else {
        return active
    }
    return active.sorted { lhs, rhs in
        if lhs.id == lastId { return true }
        if rhs.id == lastId { return false }
        return false
    }
}

private func makeAccountEntity(_ acc: Account, in doc: LedgerDocument) -> AccountAppEntity {
    let bal = LedgerCalculator.accountBalance(for: acc.id, in: doc)
    let tailPart = acc.tail.isEmpty ? acc.bank : (acc.bank.isEmpty ? "尾号\(acc.tail)" : "\(acc.bank) \(acc.tail)")
    let balPart = "余额 \(MoneyMath.format(bal))"
    let subtitle = tailPart.isEmpty ? balPart : "\(tailPart) · \(balPart)"
    return AccountAppEntity(id: acc.id, name: acc.name, subtitle: subtitle, isCredit: acc.effectiveKind == .credit)
}

private func makeTemplateEntity(_ tpl: TransactionTemplate, in doc: LedgerDocument) -> TemplateAppEntity {
    let vis = CategoryVisuals.resolve(category: tpl.category, type: tpl.type, customStyles: doc.categoryStyles)
    let accName = doc.account(by: tpl.accountId)?.name ?? ""
    var parts: [String] = [tpl.type.title, tpl.category]
    if let amt = tpl.amount, amt > 0 { parts.append(MoneyMath.format(amt)) }
    if !accName.isEmpty { parts.append(accName) }
    return TemplateAppEntity(id: tpl.id, title: tpl.title, subtitle: parts.joined(separator: " · "), iconName: vis.icon)
}

private func resolveOrCreateAccount(entity: AccountAppEntity?, in doc: inout LedgerDocument) -> Account {
    if let entity, entity.id != "__default__", let found = doc.accounts.first(where: { $0.id == entity.id }) {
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
