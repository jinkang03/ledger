import Foundation

// MARK: - Math & Date Utilities

public enum MoneyMath {
    /// Converts a currency amount to integer cents to avoid floating-point drift.
    public static func toCents(_ value: Double) -> Int64 {
        guard value.isFinite else { return 0 }
        return Int64((min(9_999_999_999.99, max(-9_999_999_999.99, value)) * 100.0).rounded())
    }

    public static func fromCents(_ cents: Int64) -> Double {
        Double(cents) / 100.0
    }

    public static func round2(_ value: Double) -> Double {
        fromCents(toCents(value))
    }

    public static func parseAmount(_ raw: String) -> Double? {
        let cleaned = raw
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "¥", with: "")
            .replacingOccurrences(of: "￥", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite, value > 0, value <= 999_999_999.99 else {
            return nil
        }
        return round2(value) > 0 ? round2(value) : nil
    }

    public static func format(_ value: Double, signed: Bool = false, hidden: Bool = false) -> String {
        if hidden { return "¥••••" }
        let rounded = round2(value)
        let absVal = abs(rounded)
        let formatted = absVal.formatted(
            .number
                .locale(Locale(identifier: "zh_CN"))
                .precision(.fractionLength(0...2))
        )
        if rounded < 0 {
            return "-¥\(formatted)"
        }
        if signed && rounded > 0 {
            return "+¥\(formatted)"
        }
        return "¥\(formatted)"
    }
}

public enum LedgerDate {
    public static func todayISO(now: Date = Date(), calendar: Calendar = .current) -> String {
        isoString(from: now, calendar: calendar)
    }

    public static func yesterdayISO(now: Date = Date(), calendar: Calendar = .current) -> String {
        let date = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        return isoString(from: date, calendar: calendar)
    }

    public static func isoString(from date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    public static func date(from iso: String, calendar: Calendar = .current) -> Date? {
        guard let (y, m, d) = components(of: iso) else { return nil }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = 12
        return calendar.date(from: comps)
    }

    public static func components(of iso: String) -> (year: Int, month: Int, day: Int)? {
        let normalized = normalize(iso)
        let parts = normalized.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]),
              (1900...2200).contains(y),
              (1...12).contains(m),
              (1...31).contains(d) else {
            return nil
        }
        return (y, m, d)
    }

    public static func year(of iso: String) -> Int {
        components(of: iso)?.year ?? 0
    }

    public static func month(of iso: String) -> Int {
        components(of: iso)?.month ?? 0
    }

    public static func day(of iso: String) -> Int {
        components(of: iso)?.day ?? 0
    }

    public static func yearMonth(of iso: String) -> String {
        guard let (y, m, _) = components(of: iso) else { return String(iso.prefix(7)) }
        return String(format: "%04d-%02d", y, m)
    }

    /// Normalizes YYYY/M/D, YYYY.M.D, YYYY-MM-DDTHH:mm:ss into YYYY-MM-DD.
    public static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let datePart = trimmed.split(whereSeparator: { $0 == "T" || $0 == " " }).first.map(String.init) ?? trimmed
        let parts = datePart.split(whereSeparator: { $0 == "-" || $0 == "/" || $0 == "." })
        if parts.count == 3,
           let y = Int(parts[0]),
           let m = Int(parts[1]),
           let d = Int(parts[2]),
           (1900...2200).contains(y),
           (1...12).contains(m),
           (1...31).contains(d) {
            return String(format: "%04d-%02d-%02d", y, m, d)
        }
        return String(datePart.prefix(10))
    }

    public static func weekdayChinese(of iso: String) -> String {
        guard let date = date(from: iso) else { return "" }
        let idx = Calendar.current.component(.weekday, from: date) - 1
        let labels = ["日", "一", "二", "三", "四", "五", "六"]
        guard labels.indices.contains(idx) else { return "" }
        return labels[idx]
    }

    public static func excelWeekdayLabel(of iso: String) -> String {
        guard let date = date(from: iso) else { return "" }
        let weekday = Calendar.current.component(.weekday, from: date) // 1=Sun, 7=Sat
        switch weekday {
        case 1, 7: return "周末"
        case 2: return "一"
        case 3: return "二"
        case 4: return "三"
        case 5: return "四"
        case 6: return "五"
        default: return ""
        }
    }

    public static func niceDayTitle(_ iso: String, now: Date = Date()) -> String {
        guard let (_, m, d) = components(of: iso) else { return iso }
        let today = todayISO(now: now)
        let yesterday = yesterdayISO(now: now)
        let prefix: String
        if iso == today {
            prefix = "今天 · "
        } else if iso == yesterday {
            prefix = "昨天 · "
        } else {
            prefix = ""
        }
        let wd = weekdayChinese(of: iso)
        return "\(prefix)\(m)月\(d)日" + (wd.isEmpty ? "" : " 周\(wd)")
    }

    public static func daysInMonth(year: Int, month: Int, calendar: Calendar = .current) -> Int {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let date = calendar.date(from: comps),
              let range = calendar.range(of: .day, in: .month, for: date) else {
            return 30
        }
        return range.count
    }

    public static func clampedISO(year: Int, month: Int, day: Int) -> String {
        let cal = Calendar(identifier: .gregorian)
        let maxDay = daysInMonth(year: year, month: month, calendar: cal)
        let clamped = min(max(day, 1), maxDay)
        return String(format: "%04d-%02d-%02d", year, month, clamped)
    }

    public static func addMonths(_ delta: Int, toYearMonth ym: String) -> (year: Int, month: Int)? {
        let parts = ym.split(separator: "-")
        guard parts.count == 2, let y = Int(parts[0]), let m = Int(parts[1]), (1...12).contains(m) else { return nil }
        let total = y * 12 + (m - 1) + delta
        guard total >= 12 else { return nil }
        return (total / 12, (total % 12) + 1)
    }
}

// MARK: - Core Schema 1 Models (Backward Compatible)

public struct LedgerDocument: Codable, Equatable, Sendable {
    public var meta: LedgerMeta
    public var settings: LedgerSettings
    public var accounts: [Account]
    public var incomeCategories: [String]
    public var expenseCategories: [ExpenseCategory]
    public var goals: [SavingsGoal]
    public var transactions: [Transaction]
    public var allocations: [Allocation]
    public var templates: [TransactionTemplate]
    public var recurringRules: [RecurringRule]
    /// Optional per-category visual customizations (icon SF Symbol + hex tint).
    public var categoryStyles: [String: CategoryStyle]
    /// Soft-delete tombstones (`recordId -> deletedAt timestamp`) to prevent resurrection during cross-device merge.
    public var deletedIds: [String: Double]
    var plan = FinancePlan()

    public init(
        meta: LedgerMeta = LedgerMeta(),
        settings: LedgerSettings = LedgerSettings(),
        accounts: [Account] = [],
        incomeCategories: [String] = [],
        expenseCategories: [ExpenseCategory] = [],
        goals: [SavingsGoal] = [],
        transactions: [Transaction] = [],
        allocations: [Allocation] = [],
        templates: [TransactionTemplate] = [],
        recurringRules: [RecurringRule] = [],
        categoryStyles: [String: CategoryStyle] = [:],
        deletedIds: [String: Double] = [:]
    ) {
        self.meta = meta
        self.settings = settings
        self.accounts = accounts
        self.incomeCategories = incomeCategories
        self.expenseCategories = expenseCategories
        self.goals = goals
        self.transactions = transactions
        self.allocations = allocations
        self.templates = templates
        self.recurringRules = recurringRules
        self.categoryStyles = categoryStyles
        self.deletedIds = deletedIds
    }

    enum CodingKeys: String, CodingKey {
        case meta, settings, accounts, incomeCategories, expenseCategories, goals, transactions, allocations, templates, recurringRules, categoryStyles, deletedIds, plan
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.meta = try c.decodeIfPresent(LedgerMeta.self, forKey: .meta) ?? LedgerMeta()
        self.settings = try c.decodeIfPresent(LedgerSettings.self, forKey: .settings) ?? LedgerSettings()
        self.accounts = try c.decodeIfPresent([Account].self, forKey: .accounts) ?? []
        self.incomeCategories = try c.decodeIfPresent([String].self, forKey: .incomeCategories) ?? Self.defaultIncomeCategories
        self.expenseCategories = try c.decodeIfPresent([ExpenseCategory].self, forKey: .expenseCategories) ?? Self.defaultExpenseCategories
        self.goals = try c.decodeIfPresent([SavingsGoal].self, forKey: .goals) ?? []
        self.plan = try c.decodeIfPresent(FinancePlan.self, forKey: .plan) ?? FinancePlan()
        self.transactions = try c.decode([Transaction].self, forKey: .transactions)
        self.allocations = try c.decodeIfPresent([Allocation].self, forKey: .allocations) ?? []
        self.templates = try c.decodeIfPresent([TransactionTemplate].self, forKey: .templates) ?? []
        self.recurringRules = try c.decodeIfPresent([RecurringRule].self, forKey: .recurringRules) ?? []
        self.categoryStyles = try c.decodeIfPresent([String: CategoryStyle].self, forKey: .categoryStyles) ?? [:]
        self.deletedIds = try c.decodeIfPresent([String: Double].self, forKey: .deletedIds) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(plan, forKey: .plan)
        try c.encode(meta, forKey: .meta)
        try c.encode(settings, forKey: .settings)
        try c.encode(accounts, forKey: .accounts)
        try c.encode(incomeCategories, forKey: .incomeCategories)
        try c.encode(expenseCategories, forKey: .expenseCategories)
        try c.encode(goals, forKey: .goals)
        try c.encode(transactions, forKey: .transactions)
        try c.encode(allocations, forKey: .allocations)
        if !templates.isEmpty {
            try c.encode(templates, forKey: .templates)
        }
        if !recurringRules.isEmpty {
            try c.encode(recurringRules, forKey: .recurringRules)
        }
        if !categoryStyles.isEmpty {
            try c.encode(categoryStyles, forKey: .categoryStyles)
        }
        if !deletedIds.isEmpty {
            try c.encode(deletedIds, forKey: .deletedIds)
        }
    }

    public static let defaultIncomeCategories: [String] = [
        "工资", "奖金", "兼职", "投资收益", "公积金提取", "其他收入"
    ]

    public static let defaultExpenseCategories: [ExpenseCategory] = [
        ExpenseCategory(name: "餐饮", budget: 0),
        ExpenseCategory(name: "日常", budget: 0),
        ExpenseCategory(name: "交通", budget: 0),
        ExpenseCategory(name: "购物", budget: 0),
        ExpenseCategory(name: "娱乐", budget: 0),
        ExpenseCategory(name: "住房", budget: 0),
        ExpenseCategory(name: "其他", budget: 0)
    ]

    /// Clean empty ledger with no personal bank cards or historical records.
    public static func empty() -> LedgerDocument {
        LedgerDocument(
            meta: LedgerMeta(schema: 1, app: "记账", currency: "CNY", platforms: ["ios", "windows"], source: nil),
            settings: LedgerSettings(hidePing: false),
            accounts: [],
            incomeCategories: defaultIncomeCategories,
            expenseCategories: defaultExpenseCategories,
            goals: [],
            transactions: [],
            allocations: [],
            templates: [],
            recurringRules: []
        )
    }

    public func account(by id: String) -> Account? {
        accounts.first { $0.id == id }
    }

    public var activeAccounts: [Account] {
        accounts.filter { !($0.archived ?? false) }
    }
}

public struct CategoryStyle: Codable, Equatable, Hashable, Sendable {
    public var icon: String
    public var tint: String

    public init(icon: String, tint: String) {
        self.icon = icon
        self.tint = tint
    }
}

public struct LedgerMeta: Codable, Equatable, Sendable {
    public var schema: Int
    public var app: String
    public var currency: String
    public var platforms: [String]
    public var source: String?

    public init(
        schema: Int = 1,
        app: String = "记账",
        currency: String = "CNY",
        platforms: [String] = ["ios", "windows"],
        source: String? = nil
    ) {
        self.schema = schema
        self.app = app
        self.currency = currency
        self.platforms = platforms
        self.source = source
    }

    enum CodingKeys: String, CodingKey {
        case schema, app, currency, platforms, source
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schema = try c.decodeIfPresent(Int.self, forKey: .schema) ?? 1
        self.app = try c.decodeIfPresent(String.self, forKey: .app) ?? "记账"
        self.currency = try c.decodeIfPresent(String.self, forKey: .currency) ?? "CNY"
        self.platforms = try c.decodeIfPresent([String].self, forKey: .platforms) ?? ["ios", "windows"]
        self.source = try c.decodeIfPresent(String.self, forKey: .source)
    }
}

public struct LedgerSettings: Codable, Equatable, Sendable {
    public var hidePing: Bool
    /// Optional independent monthly total budget (CNY). When nil or <= 0, falls back to sum of category budgets.
    public var monthlyTotalBudget: Double?

    public init(hidePing: Bool = false, monthlyTotalBudget: Double? = nil) {
        self.hidePing = hidePing
        if let b = monthlyTotalBudget, b > 0 {
            self.monthlyTotalBudget = MoneyMath.round2(b)
        } else {
            self.monthlyTotalBudget = nil
        }
    }

    enum CodingKeys: String, CodingKey {
        case hidePing, monthlyTotalBudget
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.hidePing = try c.decodeIfPresent(Bool.self, forKey: .hidePing) ?? false
        if let raw = try c.decodeIfPresent(Double.self, forKey: .monthlyTotalBudget), raw > 0 {
            self.monthlyTotalBudget = MoneyMath.round2(raw)
        } else {
            self.monthlyTotalBudget = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(hidePing, forKey: .hidePing)
        if let b = monthlyTotalBudget, b > 0 {
            try c.encode(MoneyMath.round2(b), forKey: .monthlyTotalBudget)
        }
    }
}

public enum AccountKind: String, Codable, CaseIterable, Sendable {
    case debit
    case credit

    public var title: String {
        switch self {
        case .debit: return "储蓄 / 现金"
        case .credit: return "信用 / 负债"
        }
    }
}

public struct Account: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var bank: String
    public var tail: String
    public var tint: String
    public var initialBalance: Double?
    public var kind: AccountKind?
    public var archived: Bool?
    public var savingsOnly: Bool?
    /// Optional credit limit for credit accounts (CNY).
    public var creditLimit: Double?
    /// Optional monthly billing statement day (1...31) for credit accounts.
    public var statementDay: Int?
    /// Optional monthly repayment due day (1...31) for credit accounts.
    public var dueDay: Int?

    public init(
        id: String = "ac-" + UUID().uuidString.prefix(8).lowercased(),
        name: String,
        bank: String = "",
        tail: String = "",
        tint: String = "#007aff",
        initialBalance: Double? = nil,
        kind: AccountKind? = nil,
        archived: Bool? = nil,
        creditLimit: Double? = nil,
        statementDay: Int? = nil,
        dueDay: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.bank = bank
        self.tail = tail
        self.tint = tint
        self.initialBalance = initialBalance
        self.kind = kind
        self.archived = archived
        if let limit = creditLimit, limit > 0 {
            self.creditLimit = MoneyMath.round2(limit)
        } else {
            self.creditLimit = nil
        }
        self.statementDay = statementDay.flatMap { (1...31).contains($0) ? $0 : nil }
        self.dueDay = dueDay.flatMap { (1...31).contains($0) ? $0 : nil }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, bank, tail, tint, initialBalance, kind, archived, savingsOnly, creditLimit, statementDay, dueDay
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.bank = try c.decodeIfPresent(String.self, forKey: .bank) ?? ""
        self.tail = try c.decodeIfPresent(String.self, forKey: .tail) ?? ""
        self.tint = try c.decodeIfPresent(String.self, forKey: .tint) ?? "#007aff"
        self.initialBalance = try c.decodeIfPresent(Double.self, forKey: .initialBalance)
        self.kind = try c.decodeIfPresent(AccountKind.self, forKey: .kind)
        self.archived = try c.decodeIfPresent(Bool.self, forKey: .archived)
        self.savingsOnly = try c.decodeIfPresent(Bool.self, forKey: .savingsOnly)
        if let lim = try c.decodeIfPresent(Double.self, forKey: .creditLimit), lim > 0 {
            self.creditLimit = MoneyMath.round2(lim)
        } else {
            self.creditLimit = nil
        }
        self.statementDay = (try c.decodeIfPresent(Int.self, forKey: .statementDay)).flatMap { (1...31).contains($0) ? $0 : nil }
        self.dueDay = (try c.decodeIfPresent(Int.self, forKey: .dueDay)).flatMap { (1...31).contains($0) ? $0 : nil }
    }

    public var effectiveInitialBalance: Double {
        MoneyMath.round2(initialBalance ?? 0)
    }

    public var effectiveKind: AccountKind {
        kind ?? .debit
    }

    public var isArchived: Bool {
        archived ?? false
    }

    public var hasCreditCardMeta: Bool {
        effectiveKind == .credit && (creditLimit != nil || statementDay != nil || dueDay != nil)
    }
}

public struct ExpenseCategory: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var budget: Double

    public init(name: String, budget: Double = 0) {
        self.name = name
        self.budget = MoneyMath.round2(max(0, budget))
    }

    enum CodingKeys: String, CodingKey {
        case name, budget
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try c.decode(String.self, forKey: .name)
        let rawBudget = try c.decodeIfPresent(Double.self, forKey: .budget) ?? 0
        self.budget = MoneyMath.round2(max(0, rawBudget))
    }
}

public struct SavingsGoal: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var target: Double
    public var due: String
    public var savingsAccountsOnly: Bool? = nil
    public var monthlyCents: Int64? = nil
    /// Optional account ID; when nil, progress tracks global net worth.
    public var accountId: String?

    public init(
        id: String = "g-" + UUID().uuidString.prefix(8).lowercased(),
        name: String,
        target: Double,
        due: String,
        accountId: String? = nil
    ) {
        self.id = id
        self.name = name
        self.target = MoneyMath.round2(max(0, target))
        self.due = LedgerDate.normalize(due)
        self.accountId = accountId
    }

    enum CodingKeys: String, CodingKey {
        case id, name, target, due, accountId, monthlyCents, savingsAccountsOnly
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.savingsAccountsOnly = try c.decodeIfPresent(Bool.self, forKey: .savingsAccountsOnly)
        self.monthlyCents = try c.decodeIfPresent(Int64.self, forKey: .monthlyCents)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? ("g-" + UUID().uuidString.prefix(8).lowercased())
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "储蓄目标"
        self.target = MoneyMath.round2(max(0, try c.decodeIfPresent(Double.self, forKey: .target) ?? 0))
        self.due = LedgerDate.normalize(try c.decodeIfPresent(String.self, forKey: .due) ?? "")
        self.accountId = try c.decodeIfPresent(String.self, forKey: .accountId)
    }
}

public enum TransactionType: String, Codable, CaseIterable, Sendable {
    case expense
    case income
    case transfer

    public var title: String {
        switch self {
        case .expense: return "支出"
        case .income: return "收入"
        case .transfer: return "转账"
        }
    }
}

public enum ReimburseStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case pending
    case reimbursed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pending: return "待报销"
        case .reimbursed: return "已报销"
        }
    }
}

public struct Transaction: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var date: String
    public var type: TransactionType
    public var category: String
    public var accountId: String
    public var toAccountId: String?
    public var amount: Double
    public var note: String
    public var include: Bool
    public var createdAt: Double?
    public var updatedAt: Double?
    /// Optional reimbursement workflow status (applies to `.expense`).
    public var reimburseStatus: ReimburseStatus?
    /// Optional settled reimbursement/refund cumulative amount against this expense.
    public var reimbursedAmount: Double?
    /// Optional linked original expense transaction ID (applies to `.income` refund/reimbursement).
    public var refundForTxId: String?
    /// Optional expense category that this `.income` transaction offsets (refund / reimbursement).
    public var offsetExpenseCategory: String?
    var balanceOnly: Bool?
    var receipt: String?
    var foreignInfo: String?
    var paymentKey: String?
    /// Original expense category preserved when linking an existing ordinary expense to a loan installment, so unlinking restores it cleanly.
    var originalCategoryBeforeLoanLink: String?
    var fixedRule: String?
    var sourceAllocation: String?
    /// Optional planned/future transaction marker: excluded from actual balance & stats until confirmed.
    public var isPendingPlanned: Bool?

    public init(
        id: String = "tx-" + UUID().uuidString.lowercased(),
        date: String,
        type: TransactionType,
        category: String,
        accountId: String,
        toAccountId: String? = nil,
        amount: Double,
        note: String = "",
        include: Bool = true,
        createdAt: Double? = Date().timeIntervalSince1970,
        updatedAt: Double? = Date().timeIntervalSince1970,
        reimburseStatus: ReimburseStatus? = nil,
        reimbursedAmount: Double? = nil,
        refundForTxId: String? = nil,
        offsetExpenseCategory: String? = nil,
        isPendingPlanned: Bool? = nil
    ) {
        self.id = id
        self.date = LedgerDate.normalize(date)
        self.type = type
        self.category = category
        self.accountId = accountId
        self.toAccountId = toAccountId
        self.amount = MoneyMath.round2(amount)
        self.note = note
        self.include = include
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.reimburseStatus = type == .expense ? reimburseStatus : nil
        self.reimbursedAmount = reimbursedAmount.flatMap { $0 > 0 ? MoneyMath.round2($0) : nil }
        self.refundForTxId = (refundForTxId?.isEmpty == false) ? refundForTxId : nil
        let trimmedOffset = offsetExpenseCategory?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.offsetExpenseCategory = (type == .income && trimmedOffset?.isEmpty == false) ? trimmedOffset : nil
        self.isPendingPlanned = isPendingPlanned == true ? true : nil
    }

    enum CodingKeys: String, CodingKey {
        case id, date, type, category, accountId, toAccountId, amount, note, include, createdAt, updatedAt
        case reimburseStatus, reimbursedAmount, refundForTxId, offsetExpenseCategory, balanceOnly, receipt, foreignInfo, paymentKey, originalCategoryBeforeLoanLink, fixedRule, sourceAllocation, isPendingPlanned
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? ("tx-" + UUID().uuidString.lowercased())
        balanceOnly = try c.decodeIfPresent(Bool.self, forKey: .balanceOnly)
        receipt = try c.decodeIfPresent(String.self, forKey: .receipt)
        foreignInfo = try c.decodeIfPresent(String.self, forKey: .foreignInfo)
        paymentKey = try c.decodeIfPresent(String.self, forKey: .paymentKey)
        originalCategoryBeforeLoanLink = try c.decodeIfPresent(String.self, forKey: .originalCategoryBeforeLoanLink)
        fixedRule = try c.decodeIfPresent(String.self, forKey: .fixedRule)
        sourceAllocation = try c.decodeIfPresent(String.self, forKey: .sourceAllocation)
        let planned = try c.decodeIfPresent(Bool.self, forKey: .isPendingPlanned)
        self.isPendingPlanned = planned == true ? true : nil
        let rawDate = try c.decode(String.self, forKey: .date)
        self.date = LedgerDate.normalize(rawDate)
        let rawType = try c.decode(String.self, forKey: .type)
        guard let parsedType = TransactionType(rawValue: rawType) else {
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "无法识别的流水类型「\(rawType)」")
        }
        self.type = parsedType
        self.category = try c.decodeIfPresent(String.self, forKey: .category) ?? (self.type == .transfer ? "转账" : "未分类")
        self.accountId = try c.decodeIfPresent(String.self, forKey: .accountId) ?? ""
        self.toAccountId = try c.decodeIfPresent(String.self, forKey: .toAccountId)
        self.amount = MoneyMath.round2(try c.decode(Double.self, forKey: .amount))
        self.note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        self.include = try c.decodeIfPresent(Bool.self, forKey: .include) ?? true
        self.createdAt = try c.decodeIfPresent(Double.self, forKey: .createdAt)
        self.updatedAt = try c.decodeIfPresent(Double.self, forKey: .updatedAt)
        self.reimburseStatus = try c.decodeIfPresent(ReimburseStatus.self, forKey: .reimburseStatus)
        self.reimbursedAmount = try c.decodeIfPresent(Double.self, forKey: .reimbursedAmount)
        self.refundForTxId = try c.decodeIfPresent(String.self, forKey: .refundForTxId)
        let rawOffset = try c.decodeIfPresent(String.self, forKey: .offsetExpenseCategory)
        let trimmedOffset = rawOffset?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.offsetExpenseCategory = (self.type == .income && trimmedOffset?.isEmpty == false) ? trimmedOffset : nil
    }

    /// Recognizes both traditional/variant "平帐" and standard "平账".
    public var isPing: Bool {
        let trimmed = category.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == "平帐" || trimmed == "平账"
    }

    /// True when an `.income` entry represents a refund or reimbursement offsetting an expense category.
    public var isExpenseOffset: Bool {
        type == .income && !(offsetExpenseCategory ?? "").isEmpty
    }

    // Early confirmation can post in December for a January obligation.
    // Supports both canonical `recurring-<rule>-YYYY-MM` and suffixed `recurring-<rule>-YYYY-MM-<6hex>`.
    var fixedPeriodMonth: String {
        if let rule = fixedRule, !rule.isEmpty {
            let prefix = "recurring-" + rule + "-"
            if id.hasPrefix(prefix) {
                let tail = String(id.dropFirst(prefix.count))
                let ym = String(tail.prefix(7))
                let boundaryOK = tail.count == 7 || (tail.count > 7 && tail[tail.index(tail.startIndex, offsetBy: 7)] == "-")
                if ym.count == 7, boundaryOK,
                   let date = LedgerDate.date(from: ym + "-01"),
                   String(LedgerDate.isoString(from: date).prefix(7)) == ym { return ym }
            }
        }
        return LedgerDate.yearMonth(of: date)
    }

    public var isReimbursePending: Bool {
        type == .expense && reimburseStatus == .pending
    }

    public var isReimbursed: Bool {
        type == .expense && reimburseStatus == .reimbursed
    }
}

public struct Allocation: Codable, Identifiable, Equatable, Hashable, Sendable {
    var incomeID: String?
    var draft: Bool?
    var share: Int64?
    var takesRemaining: Bool?
    public var id: String
    public var date: String
    public var source: String
    public var fromAccountId: String
    public var toAccountId: String
    public var amount: Double
    public var note: String
    public var createdAt: Double?

    public init(
        id: String = "al-" + UUID().uuidString.lowercased(),
        date: String,
        source: String,
        fromAccountId: String,
        toAccountId: String,
        amount: Double,
        note: String = "",
        createdAt: Double? = Date().timeIntervalSince1970
    ) {
        self.id = id
        self.date = LedgerDate.normalize(date)
        self.source = source
        self.fromAccountId = fromAccountId
        self.toAccountId = toAccountId
        self.amount = MoneyMath.round2(amount)
        self.note = note
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, date, source, fromAccountId, toAccountId, amount, note, createdAt, incomeID, draft, share, takesRemaining
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.incomeID = try c.decodeIfPresent(String.self, forKey: .incomeID)
        self.draft = try c.decodeIfPresent(Bool.self, forKey: .draft)
        self.share = try c.decodeIfPresent(Int64.self, forKey: .share)
        self.takesRemaining = try c.decodeIfPresent(Bool.self, forKey: .takesRemaining)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? ("al-" + UUID().uuidString.lowercased())
        self.date = LedgerDate.normalize(try c.decodeIfPresent(String.self, forKey: .date) ?? LedgerDate.todayISO())
        self.source = try c.decodeIfPresent(String.self, forKey: .source) ?? ""
        self.fromAccountId = try c.decodeIfPresent(String.self, forKey: .fromAccountId) ?? ""
        self.toAccountId = try c.decodeIfPresent(String.self, forKey: .toAccountId) ?? ""
        self.amount = MoneyMath.round2(try c.decodeIfPresent(Double.self, forKey: .amount) ?? 0)
        self.note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        self.createdAt = try c.decodeIfPresent(Double.self, forKey: .createdAt)
    }
}

public struct TransactionTemplate: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var type: TransactionType
    public var category: String
    public var accountId: String
    public var toAccountId: String?
    public var amount: Double?
    public var note: String

    public init(
        id: String = "tpl-" + UUID().uuidString.prefix(8).lowercased(),
        title: String,
        type: TransactionType,
        category: String,
        accountId: String,
        toAccountId: String? = nil,
        amount: Double? = nil,
        note: String = ""
    ) {
        self.id = id
        self.title = title
        self.type = type
        self.category = category
        self.accountId = accountId
        self.toAccountId = toAccountId
        self.amount = amount.map(MoneyMath.round2)
        self.note = note
    }
}

public enum RecurringPeriodStatus: String, Codable, Equatable, Hashable, Sendable {
    case pending
    case confirmed
    case skipped
    case overdue
}

public struct RecurringPeriodRecord: Codable, Equatable, Hashable, Sendable {
    public var status: RecurringPeriodStatus
    public var txId: String?
    public var updatedAt: Double

    public init(status: RecurringPeriodStatus, txId: String? = nil, updatedAt: Double = Date().timeIntervalSince1970) {
        self.status = status
        self.txId = txId
        self.updatedAt = updatedAt
    }
}

public struct RecurringRule: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var dayOfMonth: Int
    public var type: TransactionType
    public var category: String
    public var accountId: String
    public var toAccountId: String?
    public var amount: Double
    public var note: String
    public var enabled: Bool
    /// Stores the last YYYY-MM when this rule was confirmed or skipped (backward-compatible).
    public var lastHandledMonth: String?
    /// YYYY-MM when this rule started tracking; nil on legacy 3.0 rules so ancient history is never backfilled as overdue.
    public var createdMonth: String?
    public var pausedFromMonth: String? = nil
    /// Per-period status map keyed by YYYY-MM (`pending`, `confirmed`, `skipped`, `overdue`).
    public var periodStates: [String: RecurringPeriodRecord]?

    public init(
        id: String = "rec-" + UUID().uuidString.prefix(8).lowercased(),
        title: String,
        dayOfMonth: Int,
        type: TransactionType,
        category: String,
        accountId: String,
        toAccountId: String? = nil,
        amount: Double,
        note: String = "",
        enabled: Bool = true,
        lastHandledMonth: String? = nil,
        createdMonth: String? = nil,
        periodStates: [String: RecurringPeriodRecord]? = nil
    ) {
        self.id = id
        self.title = title
        self.dayOfMonth = min(max(dayOfMonth, 1), 31)
        self.type = type
        self.category = category
        self.accountId = accountId
        self.toAccountId = toAccountId
        self.amount = MoneyMath.round2(amount)
        self.note = note
        self.enabled = enabled
        self.lastHandledMonth = lastHandledMonth
        self.createdMonth = createdMonth
        self.periodStates = periodStates
    }

    enum CodingKeys: String, CodingKey {
        case id, title, dayOfMonth, type, category, accountId, toAccountId, amount, note, enabled
        case lastHandledMonth, createdMonth, periodStates, pausedFromMonth
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.title = try c.decode(String.self, forKey: .title)
        self.dayOfMonth = min(max(try c.decodeIfPresent(Int.self, forKey: .dayOfMonth) ?? 1, 1), 31)
        self.type = try c.decodeIfPresent(TransactionType.self, forKey: .type) ?? .expense
        self.category = try c.decodeIfPresent(String.self, forKey: .category) ?? "其他"
        self.accountId = try c.decodeIfPresent(String.self, forKey: .accountId) ?? ""
        self.toAccountId = try c.decodeIfPresent(String.self, forKey: .toAccountId)
        self.amount = MoneyMath.round2(try c.decode(Double.self, forKey: .amount))
        self.note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        self.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.lastHandledMonth = try c.decodeIfPresent(String.self, forKey: .lastHandledMonth)
        self.createdMonth = try c.decodeIfPresent(String.self, forKey: .createdMonth)
        self.pausedFromMonth = try c.decodeIfPresent(String.self, forKey: .pausedFromMonth)
        self.periodStates = try c.decodeIfPresent([String: RecurringPeriodRecord].self, forKey: .periodStates)
    }

    public func periodStatus(for ym: String) -> RecurringPeriodStatus? {
        if let rec = periodStates?[ym] {
            return rec.status
        }
        if lastHandledMonth == ym {
            return .confirmed
        }
        return nil
    }

    public func isHandled(in ym: String) -> Bool {
        let st = periodStatus(for: ym)
        return st == .confirmed || st == .skipped
    }

    public mutating func recomputeLastHandledMonth() {
        let handledMonths = (periodStates ?? [:]).compactMap { ym, rec in
            (rec.status == .confirmed || rec.status == .skipped) ? ym : nil
        }
        if let latest = handledMonths.max() {
            lastHandledMonth = latest
        } else if periodStates != nil {
            lastHandledMonth = nil
        }
    }
}
