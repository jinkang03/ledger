import Foundation
import JavaScriptCore

struct LoanHistoryEntry: Codable, Equatable, Hashable, Sendable {
    var index: Int
    var date: String
    var principal: Int64
    var interest: Int64
    var cents: Int64
    var account: String?
    var estimated: Bool?
}

struct LoanRevisionRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var effectiveIndex: Int
    var changedAt: Double
    var apr: Int64
    var installment: Int64
    var term: Int
    var day: Int
    var account: String
    var principalBefore: Int64
    var adjustedPrincipal: Int64?
    var principalAdjustReason: String?
}

struct LoanPayoffRecord: Codable, Equatable, Hashable, Sendable {
    var date: String
    var account: String
    var totalCents: Int64
    var principalCents: Int64
    var interestCents: Int64
    var feeCents: Int64
    var txId: String
    var linkedExisting: Bool
    var settledAt: Double
    var note: String?
}

struct Loan: Codable, Identifiable, Equatable, Sendable {
    var id = UUID().uuidString
    var name: String
    var principal: Int64
    var installment: Int64
    var apr: Int64 // 年利率，单位基点
    var term: Int
    var start: String
    var day: Int
    var account: String
    /// Locked historical installment splits for paid periods prior to edits/payoff (backward-compatible).
    var lockedHistory: [LoanHistoryEntry]? = nil
    /// Revision history for parameter changes starting at an effective period.
    var revisions: [LoanRevisionRecord]? = nil
    /// Full early payoff record (archived as settled when active payoff tx exists on/before today).
    var payoff: LoanPayoffRecord? = nil
    /// Optional explicit remaining-principal calibration at a specific period index (with mandatory reason).
    var principalAdjustmentCents: Int64? = nil
    var principalAdjustmentIndex: Int? = nil
    var principalAdjustmentReason: String? = nil

    init(
        id: String = UUID().uuidString,
        name: String,
        principal: Int64,
        installment: Int64,
        apr: Int64,
        term: Int,
        start: String,
        day: Int,
        account: String,
        lockedHistory: [LoanHistoryEntry]? = nil,
        revisions: [LoanRevisionRecord]? = nil,
        payoff: LoanPayoffRecord? = nil,
        principalAdjustmentCents: Int64? = nil,
        principalAdjustmentIndex: Int? = nil,
        principalAdjustmentReason: String? = nil
    ) {
        self.id = id
        self.name = name
        self.principal = principal
        self.installment = installment
        self.apr = apr
        self.term = term
        self.start = start
        self.day = day
        self.account = account
        self.lockedHistory = lockedHistory
        self.revisions = revisions
        self.payoff = payoff
        self.principalAdjustmentCents = principalAdjustmentCents
        self.principalAdjustmentIndex = principalAdjustmentIndex
        self.principalAdjustmentReason = principalAdjustmentReason
    }

    enum CodingKeys: String, CodingKey {
        case id, name, principal, installment, apr, term, start, day, account
        case lockedHistory, revisions, payoff
        case principalAdjustmentCents, principalAdjustmentIndex, principalAdjustmentReason
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decode(String.self, forKey: .name)
        principal = try c.decode(Int64.self, forKey: .principal)
        installment = try c.decode(Int64.self, forKey: .installment)
        apr = try c.decode(Int64.self, forKey: .apr)
        term = try c.decode(Int.self, forKey: .term)
        start = try c.decode(String.self, forKey: .start)
        day = try c.decode(Int.self, forKey: .day)
        account = try c.decode(String.self, forKey: .account)
        lockedHistory = try c.decodeIfPresent([LoanHistoryEntry].self, forKey: .lockedHistory)
        revisions = try c.decodeIfPresent([LoanRevisionRecord].self, forKey: .revisions)
        payoff = try c.decodeIfPresent(LoanPayoffRecord.self, forKey: .payoff)
        principalAdjustmentCents = try c.decodeIfPresent(Int64.self, forKey: .principalAdjustmentCents)
        principalAdjustmentIndex = try c.decodeIfPresent(Int.self, forKey: .principalAdjustmentIndex)
        principalAdjustmentReason = try c.decodeIfPresent(String.self, forKey: .principalAdjustmentReason)
    }
}

struct GoalPayment: Codable, Identifiable, Equatable, Sendable {
    var id = UUID().uuidString
    var date: String
    var cents: Int64
}
struct Pocket: Codable, Identifiable, Equatable, Sendable {
    var id = UUID().uuidString
    var name: String
    var target: Int64
    var monthly: Int64
    var entries: [GoalPayment] = []
    var accountID: String? = nil
    var due: String? = nil

    func balanceCents(asOf today: String) -> Int64 {
        entries.filter { $0.date.isEmpty || $0.date <= today }.reduce(Int64(0)) { $0 + $1.cents }
    }
}
struct Distribution: Codable, Identifiable, Equatable, Sendable {
    var id = UUID().uuidString
    var name: String
    var to: String
    var percent: Bool
    var value: Int64
    var scheme: String? = nil
    var category: String? = nil
    var takesRemaining: Bool? = nil
    var order: Int? = nil
}
struct TrashItem: Codable, Identifiable, Equatable, Sendable {
    var id: String { row.id }
    var row: Transaction
    var removed: Double
}

struct FinancePlan: Codable, Equatable, Sendable {
    var frequency: PaydayFrequency = .twice
    var extraDays: [Int] = []
    var salary = 15
    var bonus = 28
    var accounts: [String] = []
    var firstLimit: Int64 = 0
    var secondLimit: Int64 = 0
    var reserve: Int64 = 0
    var monthly: [String: Double] = [:]
    var byCategory: [String: [String: Double]] = [:]
    var rollover = false
    var loans: [Loan] = []
    var pockets: [Pocket] = []
    var distributions: [Distribution] = []
    var trash: [TrashItem] = []
    var archivedExpenses: Set<String> = []
    var archivedIncomes: Set<String> = []
    var revisions: [String: Double] = [:]
    var remind = false
    var warnBudget = false
    var showCycle = true
    var vehicle: [String] = []

    // 3.0.1 / 3.1 configurable product rules (all backward-compatible with schema-1 JSON)
    var refundRestoresPhaseCap = false
    var reserveSameDayPaydayBills = false
    var matchPaydayByCategory = true
    var useCustomAccounts = false
    var salaryRuleId: String? = nil
    var bonusRuleId: String? = nil
    var salaryTxIds: [String] = []
    /// Optional monthly living-expense target (cents), excluding fixed/loan bills and transfers.
    var livingBudget: Int64 = 0

    init() {}

    enum CodingKeys: String, CodingKey {
        case frequency, extraDays, salary, bonus, accounts, firstLimit, secondLimit, reserve, monthly, byCategory, rollover
        case loans, pockets, distributions, trash, archivedExpenses, archivedIncomes, revisions
        case remind, warnBudget, showCycle, vehicle
        case refundRestoresPhaseCap, reserveSameDayPaydayBills, matchPaydayByCategory, useCustomAccounts
        case salaryRuleId, bonusRuleId, salaryTxIds, livingBudget
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        frequency = try c.decodeIfPresent(PaydayFrequency.self, forKey: .frequency) ?? .twice
        extraDays = try c.decodeIfPresent([Int].self, forKey: .extraDays) ?? []
        salary = try c.decodeIfPresent(Int.self, forKey: .salary) ?? 15
        bonus = try c.decodeIfPresent(Int.self, forKey: .bonus) ?? 28
        accounts = try c.decodeIfPresent([String].self, forKey: .accounts) ?? []
        firstLimit = try c.decodeIfPresent(Int64.self, forKey: .firstLimit) ?? 0
        secondLimit = try c.decodeIfPresent(Int64.self, forKey: .secondLimit) ?? 0
        reserve = try c.decodeIfPresent(Int64.self, forKey: .reserve) ?? 0
        monthly = try c.decodeIfPresent([String: Double].self, forKey: .monthly) ?? [:]
        byCategory = try c.decodeIfPresent([String: [String: Double]].self, forKey: .byCategory) ?? [:]
        rollover = try c.decodeIfPresent(Bool.self, forKey: .rollover) ?? false
        loans = try c.decodeIfPresent([Loan].self, forKey: .loans) ?? []
        pockets = try c.decodeIfPresent([Pocket].self, forKey: .pockets) ?? []
        distributions = try c.decodeIfPresent([Distribution].self, forKey: .distributions) ?? []
        trash = try c.decodeIfPresent([TrashItem].self, forKey: .trash) ?? []
        archivedExpenses = try c.decodeIfPresent(Set<String>.self, forKey: .archivedExpenses) ?? []
        archivedIncomes = try c.decodeIfPresent(Set<String>.self, forKey: .archivedIncomes) ?? []
        revisions = try c.decodeIfPresent([String: Double].self, forKey: .revisions) ?? [:]
        remind = try c.decodeIfPresent(Bool.self, forKey: .remind) ?? false
        warnBudget = try c.decodeIfPresent(Bool.self, forKey: .warnBudget) ?? false
        showCycle = try c.decodeIfPresent(Bool.self, forKey: .showCycle) ?? true
        vehicle = try c.decodeIfPresent([String].self, forKey: .vehicle) ?? []
        refundRestoresPhaseCap = try c.decodeIfPresent(Bool.self, forKey: .refundRestoresPhaseCap) ?? false
        reserveSameDayPaydayBills = try c.decodeIfPresent(Bool.self, forKey: .reserveSameDayPaydayBills) ?? false
        matchPaydayByCategory = try c.decodeIfPresent(Bool.self, forKey: .matchPaydayByCategory) ?? true
        useCustomAccounts = try c.decodeIfPresent(Bool.self, forKey: .useCustomAccounts) ?? false
        salaryRuleId = try c.decodeIfPresent(String.self, forKey: .salaryRuleId)
        bonusRuleId = try c.decodeIfPresent(String.self, forKey: .bonusRuleId)
        salaryTxIds = try c.decodeIfPresent([String].self, forKey: .salaryTxIds) ?? []
        livingBudget = try c.decodeIfPresent(Int64.self, forKey: .livingBudget) ?? 0
    }

    /// Updates participating accounts while preserving `useCustomAccounts == true` when archived cards await reselection.
    mutating func updateParticipatingAccounts(useCustom: Bool, selectedActiveIds: [String], touchedSelection: Bool) {
        if useCustom {
            useCustomAccounts = true
            if touchedSelection || !selectedActiveIds.isEmpty {
                accounts = selectedActiveIds.sorted()
            }
        } else {
            useCustomAccounts = false
            accounts = []
        }
    }
}

struct PlanResult: Decodable, Sendable {
    struct Bill: Decodable, Identifiable, Sendable {
        let id, title, date, kind: String
        let cents: Int64
        let ruleId: String?
        let month: String?
        let overdue: Bool?
        let deductsReserve: Bool?
        var account: String? = nil

        var isOverdue: Bool { overdue ?? false }
        var affectsReserve: Bool { deductsReserve ?? true }
        var effectiveMonth: String { month ?? String(date.prefix(7)) }
    }
    struct Instalment: Decodable, Identifiable, Sendable {
        let id, date: String
        let principal, interest, cents: Int64
        let paid: Bool
        let locked: Bool?
        let estimated: Bool?

        var isLocked: Bool { locked ?? false }
        var isEstimated: Bool { estimated ?? false }
    }
    struct Debt: Decodable, Identifiable, Sendable {
        let id: String
        let remaining, interest, paidInterest: Int64
        let done: Int
        let items: [Instalment]
        let settled: Bool?
        let payoffFee: Int64?

        var isSettled: Bool { settled ?? (remaining == 0 && !items.isEmpty && items.allSatisfy(\.paid)) }
        var effectivePayoffFee: Int64 { payoffFee ?? 0 }
    }
    struct Goal: Decodable, Identifiable, Sendable {
        let id, end: String
        let value, gap: Int64
        let periods: Int
    }
    struct Day: Decodable, Sendable { let income, expense: Int64 }
    struct Cost: Decodable, Identifiable, Sendable {
        var id: String { name }
        let name: String
        let cents: Int64
    }
    let cardRisks: [CardRisk]?
    let firstPhase: Bool?
    let start, end, next: String
    let nextDate: String?
    let days: Int
    let balance, spent, reserve, available, daily, projection, average, previous: Int64
    let sameDayReserve: Int64?
    let priorPhaseRefundCredit: Int64?
    let needsAccountReselect: Bool?
    let fixedSpent: Int64?
    let variableSpent: Int64?
    let upcomingMonthFixed: Int64?
    let averageMonths: Int?
    let vehicle: [String: Int64]
    let alerts: [String]
    let daysByDate: [String: Day]
    let loans: [Debt]
    let goals: [Goal]
    let scheduled: [Bill]
    let top: [Cost]
}
struct Proposal: Decodable { let amounts: [Int64]; let remaining: Int64 }

public struct RefundConflict: Identifiable, Equatable, Sendable {
    public var id: String { expenseId }
    public let expenseId: String
    public let expenseDate: String
    public let expenseCategory: String
    public let expenseAmountCents: Int64
    public let linkedRefunds: [Transaction]
    public let totalRefundCents: Int64
    public let excessCents: Int64
    public let reason: String
}

public enum RefundConflictResolution: Equatable, Sendable {
    case keepSelectedRefunds(Set<String>)
    case convertRefundToOrdinaryIncome(String)
    case excludeRefund(String)
}

public enum AllocationLinkStatus: Equatable, Sendable {
    case unlinked
    case selfRetained
    case matched([Transaction])
    case partial([Transaction], transferredCents: Int64, remainingCents: Int64)
    case mismatched([Transaction], reason: String)
}

enum PlanEngine {
    private static let source: String? = {
        #if LEDGER_TESTING
        guard let path = ProcessInfo.processInfo.environment["LEDGER_TEST_PLANNER"] else { return nil }
        let url = URL(fileURLWithPath: path)
        #else
        guard let url = Bundle.main.url(forResource: "Planner", withExtension: "js") else { return nil }
        #endif
        return try? String(contentsOf: url, encoding: .utf8)
    }()
    private static func call<T: Decodable>(_ function: String, _ input: [String:Any], as: T.Type) throws -> T {
        guard let ctx = JSContext(), let source else {
            throw LedgerStoreError.invalidDocument("缺少随包的 Planner.js")
        }
        ctx.evaluateScript(source)
        let data = try JSONSerialization.data(withJSONObject: input)
        let arg = String(decoding: data, as: UTF8.self)
        guard let result = ctx.objectForKeyedSubscript(function)?.call(withArguments: [arg])?.toString(),
              ctx.exception == nil else { throw LedgerStoreError.invalidDocument("规划计算失败，请核对输入") }
        return try JSONDecoder().decode(T.self, from: Data(result.utf8))
    }

    static func propose(_ cents: Int64, rules: [Distribution]) throws -> Proposal {
        try call("allocationProposal", ["amount":cents, "rules":try JSONSerialization.jsonObject(with: JSONEncoder().encode(rules))], as: Proposal.self)
    }

    static func run(_ doc: LedgerDocument, today: String = LedgerDate.todayISO()) throws -> PlanResult {
        let accounts: [[String:Any]] = doc.accounts.map {
            ["id":$0.id, "archived":$0.isArchived, "credit":$0.effectiveKind == .credit, "savingsOnly":$0.savingsOnly == true,
             "initial":MoneyMath.toCents($0.effectiveInitialBalance)]
        }
        let txById = Dictionary(uniqueKeysWithValues: doc.transactions.map { ($0.id, $0) })
        let rows: [[String:Any]] = doc.transactions.map { t in
            var dict: [String: Any] = [
                "id": t.id,
                "kind": t.type.rawValue,
                "date": t.date,
                "account": t.accountId,
                "to": t.toAccountId ?? "",
                "category": t.category,
                "include": t.include,
                "balanceOnly": t.balanceOnly == true,
                "planned": t.isPendingPlanned == true,
                "cents": MoneyMath.toCents(t.amount),
                "offset": t.offsetExpenseCategory ?? "",
                "payment": t.paymentKey ?? "",
                "fixed": t.fixedRule ?? "",
                "stats": LedgerCalculator.countsInStats(t, hidePing: doc.settings.hidePing)
            ]
            if let refId = t.refundForTxId {
                dict["refundFor"] = refId
                if let orig = txById[refId] {
                    dict["origDate"] = orig.date
                    dict["origFixed"] = (orig.fixedRule != nil || orig.paymentKey != nil)
                } else {
                    dict["origFixed"] = false
                }
            } else if t.isExpenseOffset {
                dict["origFixed"] = false
            }
            return dict
        }
        let rules: [[String:Any]] = doc.recurringRules.map { r in
            var dict: [String: Any] = [
                "id": r.id,
                "title": r.title,
                "account": r.accountId,
                "day": r.dayOfMonth,
                "handled": r.lastHandledMonth ?? "",
                "kind": r.type.rawValue,
                "enabled": r.enabled,
                "cents": MoneyMath.toCents(r.amount),
                "to": r.toAccountId ?? ""
            ]
            if let startMonth = r.createdMonth, !startMonth.isEmpty {
                dict["startMonth"] = startMonth
            }
            if let ps = r.periodStates, !ps.isEmpty {
                dict["states"] = ps.mapValues(\.status.rawValue)
                let txMap = ps.compactMapValues(\.txId)
                if !txMap.isEmpty {
                    dict["txIds"] = txMap
                }
            }
            return dict
        }
        var plan = doc.plan
        let activeIDs = Set(doc.activeAccounts.map(\.id))
        plan.accounts = plan.accounts.filter { activeIDs.contains($0) }
        plan.trash = []
        let budget = LedgerCalculator.budgetOverview(year: LedgerDate.year(of: today), month: LedgerDate.month(of: today), in: doc, asOf: today)
        let input: [String:Any] = ["plan":try JSONSerialization.jsonObject(with: JSONEncoder().encode(plan)),
                                   "today":today, "accounts":accounts, "transactions":rows, "rules":rules,
                                   "budget":MoneyMath.toCents(budget.totalBudget)]
        return try call("calculateLedger", input, as: PlanResult.self)
    }

    /// Runs the exact official planning engine on a non-mutating candidate document for QuickEntry preview (A3).
    static func previewCandidate(draft: Transaction, editing: Transaction?, in doc: LedgerDocument, today: String) -> PlanResult? {
        guard draft.amount > 0, doc.validAccounts(draft.accountId, draft.toAccountId, draft.type, preserving: editing) else {
            return nil
        }
        var candidate = doc
        if let editing, let idx = candidate.transactions.firstIndex(where: { $0.id == editing.id }) {
            candidate.transactions[idx] = draft
        } else {
            candidate.transactions.append(draft)
        }
        guard candidate.validateRefundInvariants(for: candidate.transactions) == nil,
              candidate.recurringSettlementConflict(for: draft, asOf: today, in: candidate.transactions) == nil,
              candidate.loanPaymentConflict(for: draft, asOf: today, in: candidate.transactions) == nil else {
            return nil
        }
        candidate.syncRecurringState(for: draft, asOf: today)
        return try? run(candidate, today: today)
    }
}

extension LedgerDocument {
    /// Checks whether a transaction actively settles a recurring rule (included, non-planned, on/before today, matching type).
    func isEffectiveRecurringSettlement(_ tx: Transaction, for rule: RecurringRule, asOf today: String) -> Bool {
        tx.include && tx.isPendingPlanned != true && tx.date <= today && tx.type == rule.type
    }

    /// Preserves legacy `lastHandledMonth` into `periodStates` before initializing `periodStates` from `nil` (A1-4).
    mutating func seededPeriodStates(forRuleAt idx: Int, excluding targetYM: String? = nil) -> [String: RecurringPeriodRecord] {
        var map = recurringRules[idx].periodStates ?? [:]
        if recurringRules[idx].periodStates == nil,
           let legacyYM = recurringRules[idx].lastHandledMonth,
           !legacyYM.isEmpty,
           legacyYM != targetYM {
            map[legacyYM] = RecurringPeriodRecord(status: .confirmed, txId: nil, updatedAt: 0)
        }
        return map
    }

    /// Synchronizes recurring rule period status when a linked transaction's effective settlement status changes (A1).
    /// Returns the reopened bill notice if a previously confirmed period was reopened back to `.pending`.
    @discardableResult
    mutating func syncRecurringState(for tx: Transaction, asOf today: String, nowTs: Double = Date().timeIntervalSince1970) -> (ruleId: String, ruleTitle: String, month: String)? {
        var reopened: (String, String, String)?
        for idx in recurringRules.indices {
            let rule = recurringRules[idx]
            let matchedStateMonth = rule.periodStates?.first(where: { $0.value.txId == tx.id })?.key
            let matchesByField = tx.fixedRule == rule.id
            guard matchesByField || matchedStateMonth != nil else { continue }
            let targetYM = matchedStateMonth ?? tx.fixedPeriodMonth
            let effective = isEffectiveRecurringSettlement(tx, for: rule, asOf: today)
            let currentStatus = rule.periodStatus(for: targetYM)
            var map = seededPeriodStates(forRuleAt: idx, excluding: targetYM)
            if effective {
                if currentStatus != .confirmed || map[targetYM]?.txId != tx.id {
                    map[targetYM] = RecurringPeriodRecord(status: .confirmed, txId: tx.id, updatedAt: nowTs)
                    recurringRules[idx].periodStates = map
                    recurringRules[idx].recomputeLastHandledMonth()
                    plan.revisions[rule.id] = nowTs
                }
            } else if currentStatus == .confirmed {
                let confirmedTxId = map[targetYM]?.txId
                let otherEffectiveExists = transactions.contains { other in
                    other.id != tx.id && other.fixedRule == rule.id && other.fixedPeriodMonth == targetYM
                        && isEffectiveRecurringSettlement(other, for: rule, asOf: today)
                }
                if (confirmedTxId == tx.id) || (confirmedTxId == nil && !otherEffectiveExists) {
                    map[targetYM] = RecurringPeriodRecord(status: .pending, txId: nil, updatedAt: nowTs)
                    recurringRules[idx].periodStates = map
                    if recurringRules[idx].lastHandledMonth == targetYM {
                        recurringRules[idx].lastHandledMonth = nil
                    }
                    recurringRules[idx].recomputeLastHandledMonth()
                    plan.revisions[rule.id] = nowTs
                    reopened = (rule.id, rule.title, targetYM)
                }
            }
        }
        return reopened
    }

    /// Auto-confirms pending recurring periods whose linked future-dated transactions have arrived by `today` (A1-1).
    @discardableResult
    mutating func syncPendingRecurringStates(asOf today: String, nowTs: Double = Date().timeIntervalSince1970) -> Bool {
        var changed = false
        for tx in transactions where tx.fixedRule != nil {
            for idx in recurringRules.indices where recurringRules[idx].id == tx.fixedRule {
                let rule = recurringRules[idx]
                guard isEffectiveRecurringSettlement(tx, for: rule, asOf: today) else { continue }
                let targetYM = tx.fixedPeriodMonth
                let status = rule.periodStatus(for: targetYM)
                if status == nil || status == .pending || status == .overdue {
                    var map = seededPeriodStates(forRuleAt: idx, excluding: targetYM)
                    map[targetYM] = RecurringPeriodRecord(status: .confirmed, txId: tx.id, updatedAt: nowTs)
                    recurringRules[idx].periodStates = map
                    recurringRules[idx].recomputeLastHandledMonth()
                    plan.revisions[rule.id] = nowTs
                    changed = true
                }
            }
        }
        return changed
    }

    /// Checks whether making `tx` effective would collide with another active settlement for the same recurring period (A1-5).
    func recurringSettlementConflict(for tx: Transaction, asOf today: String, in candidateTransactions: [Transaction]? = nil) -> String? {
        let pool = candidateTransactions ?? transactions
        for rule in recurringRules {
            let matchedStateMonth = rule.periodStates?.first(where: { $0.value.txId == tx.id })?.key
            guard tx.fixedRule == rule.id || matchedStateMonth != nil else { continue }
            guard isEffectiveRecurringSettlement(tx, for: rule, asOf: today) else { continue }
            let targetYM = matchedStateMonth ?? tx.fixedPeriodMonth
            let existingTxId = rule.periodStates?[targetYM]?.txId
            let collides = pool.contains { other in
                guard other.id != tx.id, isEffectiveRecurringSettlement(other, for: rule, asOf: today) else { return false }
                if let existingTxId, other.id == existingTxId { return true }
                return other.fixedRule == rule.id && other.fixedPeriodMonth == targetYM
            }
            if collides {
                return "该期固定账单「\(rule.title)」(\(targetYM))已存在有效扣款，避免重复入账"
            }
        }
        return nil
    }

    /// True when a transaction actively settles a loan installment (matches Planner.js active payment cutoff).
    func isEffectiveLoanPayment(_ tx: Transaction, asOf today: String) -> Bool {
        tx.type == .expense && tx.include && tx.balanceOnly != true && !tx.isPing && tx.isPendingPlanned != true
            && tx.date <= today && !(tx.paymentKey ?? "").isEmpty
    }

    /// Ensures at most one active transaction can bind to the same loan installment `paymentKey`.
    func loanPaymentConflict(for tx: Transaction, asOf today: String, in candidateTransactions: [Transaction]? = nil) -> String? {
        guard isEffectiveLoanPayment(tx, asOf: today), let key = tx.paymentKey else { return nil }
        let pool = candidateTransactions ?? transactions
        if pool.contains(where: { other in
            other.id != tx.id && other.paymentKey == key && isEffectiveLoanPayment(other, asOf: today)
        }) {
            return "该期贷款已存在有效还款记录，不能重复关联或重复确认"
        }
        return nil
    }
}

// MARK: - Bidirectional Loan & Recurring Overlap Detector (Phase 1A)

public struct ScheduleOverlapMatch: Identifiable, Equatable, Sendable {
    public enum Source: String, Sendable {
        case loan = "来自贷款与分期"
        case recurring = "来自固定账单"
    }
    public let id: String
    public let source: Source
    public let sourceId: String
    public let title: String
    public let accountId: String
    public let cents: Int64
    public let overlapDate: String
    public let detail: String
}

enum ScheduleOverlapDetector {
    struct ProjectedInstallment: Equatable {
        let id: String
        let date: String
        let cents: Int64
        let paid: Bool
    }

    /// Cent-exact projection matching Planner.js loan amortization (including locked history, principal calibration, and early payoff).
    static func projectInstallments(for loan: Loan, paidKeys: Set<String>, asOf today: String = LedgerDate.todayISO()) -> [ProjectedInstallment] {
        let payoffKey = "\(loan.id)-payoff"
        if let payoff = loan.payoff, payoff.date <= today, paidKeys.contains(payoffKey) {
            return []
        }
        let lockedMap = Dictionary((loan.lockedHistory ?? []).map { ($0.index, $0) }, uniquingKeysWith: { _, latest in latest })
        var remaining = loan.principal
        let startYM = String(loan.start.prefix(7))
        var out: [ProjectedInstallment] = []
        for i in 0..<loan.term where remaining > 0 || lockedMap[i] != nil {
            let id = "\(loan.id)-\(i)"
            let date: String
            let principal: Int64
            let amount: Int64
            if loan.principalAdjustmentIndex == i, let adj = loan.principalAdjustmentCents {
                remaining = max(0, adj)
            }
            if let lock = lockedMap[i] {
                if let ym = LedgerDate.addMonths(i, toYearMonth: startYM) {
                    date = lock.date.isEmpty ? LedgerDate.clampedISO(year: ym.year, month: ym.month, day: loan.day) : lock.date
                } else {
                    date = lock.date
                }
                principal = max(0, lock.principal)
                amount = lock.cents
            } else {
                guard let ym = LedgerDate.addMonths(i, toYearMonth: startYM) else { break }
                date = LedgerDate.clampedISO(year: ym.year, month: ym.month, day: loan.day)
                let fee = Int64(floor(Double(remaining) * Double(loan.apr) / 120000.0 + 0.5))
                principal = (i == loan.term - 1) ? remaining : min(remaining, max(0, loan.installment - fee))
                amount = principal + fee
            }
            remaining = max(0, remaining - principal)
            out.append(ProjectedInstallment(id: id, date: date, cents: amount, paid: paidKeys.contains(id)))
        }
        return out
    }

    private static func activePaidKeys(in doc: LedgerDocument, asOf today: String) -> Set<String> {
        Set(doc.transactions.compactMap { tx in
            doc.isEffectiveLoanPayment(tx, asOf: today) ? tx.paymentKey : nil
        })
    }

    /// Checks a candidate loan (new or edited) against active expense recurring rules and other unsettled loans.
    static func overlapsForLoan(_ candidate: Loan, in doc: LedgerDocument, asOf today: String) -> [ScheduleOverlapMatch] {
        let paidKeys = activePaidKeys(in: doc, asOf: today)
        let unpaid = projectInstallments(for: candidate, paidKeys: paidKeys, asOf: today).filter { !$0.paid }
        guard !unpaid.isEmpty else { return [] }
        var matches: [ScheduleOverlapMatch] = []

        for rule in doc.recurringRules where rule.enabled && rule.type == .expense && rule.accountId == candidate.account {
            let ruleCents = MoneyMath.toCents(rule.amount)
            let startBound = rule.createdMonth ?? ""
            for inst in unpaid where inst.cents == ruleCents {
                let ym = String(inst.date.prefix(7))
                if !startBound.isEmpty && ym < startBound { continue }
                if rule.isHandled(in: ym) { continue }
                let y = LedgerDate.year(of: inst.date), m = LedgerDate.month(of: inst.date)
                let ruleDate = LedgerDate.clampedISO(year: y, month: m, day: rule.dayOfMonth)
                if ruleDate == inst.date {
                    matches.append(ScheduleOverlapMatch(
                        id: "rule:\(rule.id):\(inst.date)",
                        source: .recurring,
                        sourceId: rule.id,
                        title: rule.title,
                        accountId: rule.accountId,
                        cents: ruleCents,
                        overlapDate: inst.date,
                        detail: "与固定账单「\(rule.title)」在 \(inst.date) 同账户同金额重叠"
                    ))
                    break
                }
            }
        }

        for other in doc.plan.loans where other.id != candidate.id && other.account == candidate.account {
            let otherUnpaid = projectInstallments(for: other, paidKeys: paidKeys, asOf: today).filter { !$0.paid }
            guard !otherUnpaid.isEmpty else { continue }
            let otherSet = Set(otherUnpaid.map { "\($0.date)|\($0.cents)" })
            if let hit = unpaid.first(where: { otherSet.contains("\($0.date)|\($0.cents)") }) {
                matches.append(ScheduleOverlapMatch(
                    id: "loan:\(other.id):\(hit.date)",
                    source: .loan,
                    sourceId: other.id,
                    title: other.name,
                    accountId: other.account,
                    cents: hit.cents,
                    overlapDate: hit.date,
                    detail: "与已有贷款「\(other.name)」在 \(hit.date) 同账户同金额重叠"
                ))
            }
        }

        return matches
    }

    /// Checks a candidate recurring rule (new, edited, or re-enabled) against active unsettled loans and other enabled recurring rules.
    static func overlapsForRecurring(_ candidate: RecurringRule, in doc: LedgerDocument, asOf today: String) -> [ScheduleOverlapMatch] {
        guard candidate.enabled else { return [] }
        let ruleCents = MoneyMath.toCents(candidate.amount)
        guard ruleCents > 0 else { return [] }
        let paidKeys = activePaidKeys(in: doc, asOf: today)
        let startBound = candidate.createdMonth ?? ""
        var matches: [ScheduleOverlapMatch] = []

        if candidate.type == .expense {
            for loan in doc.plan.loans where loan.account == candidate.accountId {
                let unpaid = projectInstallments(for: loan, paidKeys: paidKeys, asOf: today).filter { !$0.paid }
                guard !unpaid.isEmpty else { continue }
                for inst in unpaid where inst.cents == ruleCents {
                    let ym = String(inst.date.prefix(7))
                    if !startBound.isEmpty && ym < startBound { continue }
                    if candidate.isHandled(in: ym) { continue }
                    let y = LedgerDate.year(of: inst.date), m = LedgerDate.month(of: inst.date)
                    let ruleDate = LedgerDate.clampedISO(year: y, month: m, day: candidate.dayOfMonth)
                    if ruleDate == inst.date {
                        matches.append(ScheduleOverlapMatch(
                            id: "loan:\(loan.id):\(inst.date)",
                            source: .loan,
                            sourceId: loan.id,
                            title: loan.name,
                            accountId: loan.account,
                            cents: inst.cents,
                            overlapDate: inst.date,
                            detail: "与贷款「\(loan.name)」在 \(inst.date) 同账户同金额重叠"
                        ))
                        break
                    }
                }
            }
        }

        let todayYM = LedgerDate.yearMonth(of: today)
        let checkBaseYM = (!startBound.isEmpty && startBound > todayYM) ? startBound : todayYM
        for other in doc.recurringRules where other.id != candidate.id && other.enabled
            && other.type == candidate.type
            && other.accountId == candidate.accountId
            && other.toAccountId == candidate.toAccountId
            && MoneyMath.toCents(other.amount) == ruleCents {
            let otherBound = other.createdMonth ?? ""
            for offset in 0..<12 {
                guard let ym = LedgerDate.addMonths(offset, toYearMonth: checkBaseYM) else { break }
                let ymStr = String(format: "%04d-%02d", ym.year, ym.month)
                if !otherBound.isEmpty && ymStr < otherBound { continue }
                if candidate.isHandled(in: ymStr) || other.isHandled(in: ymStr) { continue }
                let d1 = LedgerDate.clampedISO(year: ym.year, month: ym.month, day: candidate.dayOfMonth)
                let d2 = LedgerDate.clampedISO(year: ym.year, month: ym.month, day: other.dayOfMonth)
                if d1 == d2 {
                    matches.append(ScheduleOverlapMatch(
                        id: "rule:\(other.id):\(d1)",
                        source: .recurring,
                        sourceId: other.id,
                        title: other.title,
                        accountId: other.accountId,
                        cents: ruleCents,
                        overlapDate: d1,
                        detail: "与固定账单「\(other.title)」在 \(d1) 同账户同金额重叠"
                    ))
                    break
                }
            }
        }

        return matches
    }

    /// Scans existing document for active loan ↔ recurring overlaps (read-only informational warning, never auto-mutates).
    static func existingLoanRecurringOverlaps(in doc: LedgerDocument, asOf today: String) -> [(loan: Loan, rule: RecurringRule, date: String, cents: Int64)] {
        let paidKeys = activePaidKeys(in: doc, asOf: today)
        var results: [(Loan, RecurringRule, String, Int64)] = []
        for loan in doc.plan.loans {
            let unpaid = projectInstallments(for: loan, paidKeys: paidKeys, asOf: today).filter { !$0.paid }
            guard !unpaid.isEmpty else { continue }
            for rule in doc.recurringRules where rule.enabled && rule.type == .expense && rule.accountId == loan.account {
                let ruleCents = MoneyMath.toCents(rule.amount)
                let startBound = rule.createdMonth ?? ""
                for inst in unpaid where inst.cents == ruleCents {
                    let ym = String(inst.date.prefix(7))
                    if !startBound.isEmpty && ym < startBound { continue }
                    if rule.isHandled(in: ym) { continue }
                    let y = LedgerDate.year(of: inst.date), m = LedgerDate.month(of: inst.date)
                    let ruleDate = LedgerDate.clampedISO(year: y, month: m, day: rule.dayOfMonth)
                    if ruleDate == inst.date {
                        results.append((loan, rule, inst.date, inst.cents))
                        break
                    }
                }
            }
        }
        return results
    }
}

extension LedgerDocument {
    func validAccounts(_ from: String, _ to: String?, _ type: TransactionType, preserving existing: Transaction? = nil) -> Bool {
        let fromOK = activeAccounts.contains(where: { $0.id == from })
            || (existing?.accountId == from && accounts.contains(where: { $0.id == from }))
        guard fromOK else { return false }
        guard type == .transfer else { return true }
        guard let to, to != from else { return false }
        return activeAccounts.contains(where: { $0.id == to })
            || (existing?.toAccountId == to && accounts.contains(where: { $0.id == to }))
    }

    func settledCents(_ id: String, in rows: [Transaction]? = nil) -> Int64 {
        let list = rows ?? transactions
        return list.lazy
            .filter { $0.include && $0.balanceOnly != true && $0.isPendingPlanned != true && $0.isExpenseOffset && $0.refundForTxId == id }
            .reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
    }

    func settled(_ id: String) -> Double {
        MoneyMath.fromCents(settledCents(id))
    }

    /// Unified refund invariant checker used by single edit, batch edit, Trash restore, import preview, and shortcuts.
    public func refundConflicts(in candidateTransactions: [Transaction]? = nil) -> [RefundConflict] {
        let rows = candidateTransactions ?? transactions
        var expensesById: [String: Transaction] = [:]
        var activeRefundsBySource: [String: [Transaction]] = [:]

        for row in rows {
            if row.type == .expense {
                expensesById[row.id] = row
            } else if row.type == .income && row.include && row.balanceOnly != true && row.isPendingPlanned != true && row.isExpenseOffset,
                      let sourceId = row.refundForTxId {
                activeRefundsBySource[sourceId, default: []].append(row)
            }
        }

        var conflicts: [RefundConflict] = []
        for (sourceId, refunds) in activeRefundsBySource {
            let totalCents = refunds.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
            guard let orig = expensesById[sourceId] else {
                conflicts.append(RefundConflict(
                    expenseId: sourceId,
                    expenseDate: refunds.first?.date ?? "",
                    expenseCategory: refunds.first?.offsetExpenseCategory ?? "原支出",
                    expenseAmountCents: 0,
                    linkedRefunds: LedgerCalculator.sortNewestFirst(refunds),
                    totalRefundCents: totalCents,
                    excessCents: totalCents,
                    reason: "原支出不存在，请核对关联回款"
                ))
                continue
            }
            if !orig.include || orig.balanceOnly == true || orig.isPendingPlanned == true {
                conflicts.append(RefundConflict(
                    expenseId: orig.id,
                    expenseDate: orig.date,
                    expenseCategory: orig.category,
                    expenseAmountCents: MoneyMath.toCents(orig.amount),
                    linkedRefunds: LedgerCalculator.sortNewestFirst(refunds),
                    totalRefundCents: totalCents,
                    excessCents: totalCents,
                    reason: "原支出未计入汇总或仅影响余额，请先恢复原支出"
                ))
                continue
            }
            let origCents = MoneyMath.toCents(orig.amount)
            if totalCents > origCents {
                conflicts.append(RefundConflict(
                    expenseId: orig.id,
                    expenseDate: orig.date,
                    expenseCategory: orig.category,
                    expenseAmountCents: origCents,
                    linkedRefunds: LedgerCalculator.sortNewestFirst(refunds),
                    totalRefundCents: totalCents,
                    excessCents: totalCents - origCents,
                    reason: "累计有效回款超过原消费金额"
                ))
            }
        }
        return conflicts.sorted { $0.expenseId < $1.expenseId }
    }

    public func validateRefundInvariants(for candidateTransactions: [Transaction]) -> String? {
        guard let first = refundConflicts(in: candidateTransactions).first else { return nil }
        return first.reason
    }

    public func allocationLinkStatus(for allocation: Allocation, asOf: String? = nil) -> AllocationLinkStatus {
        allocationLinkStatus(for: allocation, linked: transactions.filter { $0.sourceAllocation == allocation.id }, asOf: asOf)
    }

    func allocationLinkStatus(for allocation: Allocation, linked: [Transaction], asOf: String?) -> AllocationLinkStatus {
        if allocation.fromAccountId == allocation.toAccountId {
            return .selfRetained
        }
        guard !linked.isEmpty else { return .unlinked }

        let targetCents = MoneyMath.toCents(allocation.amount)
        for tx in linked {
            if !tx.include || tx.balanceOnly == true || tx.isPendingPlanned == true || (asOf.map { tx.date > $0 } ?? false) {
                return .mismatched(linked, reason: "关联转账未生效，请核对日期和统计状态")
            }
            if tx.type != .transfer || tx.accountId != allocation.fromAccountId || tx.toAccountId != allocation.toAccountId {
                return .mismatched(linked, reason: "关联记录的账户方向或类型已变动")
            }
        }
        let totalCents = linked.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
        if totalCents == targetCents {
            return .matched(linked)
        }
        if totalCents < targetCents {
            return .partial(linked, transferredCents: totalCents, remainingCents: targetCents - totalCents)
        }
        return .mismatched(linked, reason: "关联转账金额已超过计划金额")
    }

    public func candidateTransfers(
        for allocation: Allocation,
        cycleStart: String? = nil,
        cycleEnd: String? = nil,
        includeHistory: Bool = false
    ) -> [Transaction] {
        let baseDate = LedgerDate.date(from: allocation.date)
        return LedgerCalculator.sortNewestFirst(transactions.filter { tx in
            guard tx.type == .transfer,
                  tx.accountId == allocation.fromAccountId,
                  tx.toAccountId == allocation.toAccountId,
                  tx.sourceAllocation == nil, tx.balanceOnly != true, tx.fixedRule == nil,
                  tx.include,
                  tx.isPendingPlanned != true else { return false }
            if includeHistory { return true }
            if let s = cycleStart, let e = cycleEnd, tx.date >= s && tx.date <= e {
                return true
            }
            if let b = baseDate, let d = LedgerDate.date(from: tx.date) {
                return abs(d.timeIntervalSince(b)) <= 15 * 86400
            }
            return true
        })
    }

    mutating func reconcileOffsets(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        var totals: [String: Int64] = [:]
        for t in transactions where t.include && t.balanceOnly != true && t.isPendingPlanned != true && t.isExpenseOffset {
            if let key = t.refundForTxId { totals[key,default:0] += MoneyMath.toCents(t.amount) }
        }
        for i in transactions.indices where transactions[i].type == .expense && ids.contains(transactions[i].id) {
            let paid = totals[transactions[i].id] ?? 0
            transactions[i].reimbursedAmount = paid > 0 ? MoneyMath.fromCents(paid) : nil
            if transactions[i].reimburseStatus != nil {
                let complete = paid >= MoneyMath.toCents(transactions[i].amount)
                transactions[i].reimburseStatus = complete ? .reimbursed : .pending
            }
        }
    }

    mutating func recover(_ item: TrashItem) {
        guard !transactions.contains(where: { $0.id == item.id }) else { return }
        var t = item.row
        t.updatedAt = Date().timeIntervalSince1970
        transactions.append(t)
        deletedIds.removeValue(forKey: t.id)
        plan.trash.removeAll { $0.id == t.id }
        reconcileOffsets([t.refundForTxId ?? t.id])
    }

    func monthLimit(_ ym: String) -> Double {
        if let v = plan.monthly[ym], v > 0 { return v }
        if plan.monthly[ym] == nil, let v = settings.monthlyTotalBudget, v > 0 { return v }
        let activeNames = Set(expenseCategories.map(\.name))
        let activeSum = expenseCategories.reduce(0.0) { $0 + (plan.byCategory[ym]?[$1.name] ?? $1.budget) }
        let archivedOverrideSum = (plan.byCategory[ym] ?? [:]).reduce(0.0) { partial, entry in
            activeNames.contains(entry.key) ? partial : partial + max(0, entry.value)
        }
        return MoneyMath.round2(activeSum + archivedOverrideSum)
    }

    func statementDue(_ card: Account, now: Date = Date()) -> Double {
        guard let d = card.statementDay else { return max(0, -LedgerCalculator.accountBalance(for: card.id, in: self, asOf: LedgerDate.todayISO(now: now))) }
        let cal = Calendar.current
        let nowDay = cal.component(.day, from: now)
        let y = cal.component(.year, from: now), m = cal.component(.month, from: now)
        let end = min(d, LedgerDate.daysInMonth(year: y, month: m))
        let base = nowDay >= end ? now : cal.date(byAdding: .month, value: -1, to: now) ?? now
        let yy = cal.component(.year, from: base), mm = cal.component(.month, from: base)
        let cutoff = String(format: "%04d-%02d-%02d", yy, mm, min(d,LedgerDate.daysInMonth(year: yy, month: mm)))
        let today = LedgerDate.todayISO(now: now)
        var debt = -MoneyMath.toCents(card.effectiveInitialBalance)
        for t in transactions where t.include && t.isPendingPlanned != true && t.date <= today {
            if t.accountId == card.id && t.type == .income { debt -= MoneyMath.toCents(t.amount) }
            if t.type == .transfer && t.toAccountId == card.id { debt -= MoneyMath.toCents(t.amount) }
            if t.accountId == card.id && t.type != .income && t.date <= cutoff { debt += MoneyMath.toCents(t.amount) }
        }
        return MoneyMath.fromCents(max(0,debt))
    }
}

extension LedgerDocument {
    mutating func absorbAppends(_ disk: LedgerDocument, since base: LedgerDocument) {
        let ids = Set((transactions + base.transactions).map(\.id))
        let accountIDs = Set((accounts + base.accounts).map(\.id))
        let newRows = disk.transactions.filter { !ids.contains($0.id) && deletedIds[$0.id] == nil }
        transactions.append(contentsOf: newRows)
        accounts.append(contentsOf: disk.accounts.filter { !accountIDs.contains($0.id) })
        for c in disk.incomeCategories where !base.incomeCategories.contains(c) && !incomeCategories.contains(c) { incomeCategories.append(c) }
        for c in disk.expenseCategories where !base.expenseCategories.contains(c) && !expenseCategories.contains(where: { $0.name == c.name }) { expenseCategories.append(c) }
    }
}
