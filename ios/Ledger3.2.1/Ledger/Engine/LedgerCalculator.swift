import Foundation

// MARK: - Reporting & Query Value Types

public enum DeltaDirection: Sendable, Equatable {
    case up
    case down
    case flat
}

public struct PeriodDelta: Sendable, Equatable {
    public let direction: DeltaDirection
    public let text: String
    public let isFavorable: Bool
}

public struct PeriodSummary: Sendable, Equatable {
    public let year: Int
    /// 0 means full year; 1...12 means specific month.
    public let month: Int
    public let income: Double
    public let expense: Double
    public let balance: Double
    public let transferVolume: Double
    public let savingsRate: Double?
    public let transactionCount: Int
    public let incomeDelta: PeriodDelta?
    public let expenseDelta: PeriodDelta?
    public let balanceDelta: PeriodDelta?
    public let countedTransactions: [Transaction]
}

public struct MonthlyPoint: Identifiable, Sendable, Equatable {
    public var id: Int { month }
    public let year: Int
    public let month: Int
    public let income: Double
    public let expense: Double
    public var balance: Double { MoneyMath.round2(income - expense) }
}

public struct NetWorthPoint: Identifiable, Sendable, Equatable {
    public var id: String { "\(year)-\(month)" }
    public let year: Int
    public let month: Int
    public let label: String
    public let netWorth: Double
}

public struct AccountPeriodStats: Sendable, Equatable {
    public let income: Double
    public let expense: Double
    public let transferIn: Double
    public let transferOut: Double
}

public struct CreditCardInfo: Sendable, Equatable {
    public let usedAmount: Double
    public let creditLimit: Double?
    public let availableCredit: Double?
    public let utilizationRatio: Double
    public let statementDay: Int?
    public let dueDay: Int?
    public let daysUntilStatement: Int?
    public let daysUntilDue: Int?
}

public struct CategorySlice: Identifiable, Sendable, Equatable {
    public var id: String { name }
    public let name: String
    public let amount: Double
    public let share: Double
    public let count: Int
}

public struct CategoryNetRow: Identifiable, Sendable, Equatable {
    public var id: String { name }
    public let name: String
    public let grossExpense: Double
    public let refundOffset: Double
    public let netExpense: Double
    public let count: Int
}

public struct CategoryBudgetItem: Identifiable, Sendable, Equatable {
    public var id: String { name }
    public let name: String
    public let spent: Double
    public let budget: Double
    public var ratio: Double { budget > 0 ? spent / budget : 0.0 }
    public var percent: Int { budget > 0 ? Int((spent / budget * 100).rounded()) : 0 }
    public var isOver: Bool { budget > 0 && MoneyMath.toCents(spent) > MoneyMath.toCents(budget) }
    public var isWarning: Bool { budget > 0 && ratio >= 0.8 && !isOver }
}

public struct BudgetOverview: Sendable, Equatable {
    public let totalBudget: Double
    public let baseBudget: Double
    public let rolloverAmount: Double
    public let categoryBudgetSum: Double
    public let usesCustomTotalBudget: Bool
    public let totalSpent: Double
    public let remaining: Double
    public let ratio: Double
    public let dailyAllowance: Double?
    public let daysRemaining: Int?
    public let items: [CategoryBudgetItem]
}

public enum LedgerTypeFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "全部"
    case expense = "支出"
    case income = "收入"
    case transfer = "转账"
    case reimbursePending = "待报销"
    case refund = "退款/报销"
    case ping = "平账"
    case excluded = "不计入"

    public var id: String { rawValue }
}

public enum LedgerSortOrder: String, CaseIterable, Identifiable, Sendable {
    case dateDesc = "时间最新"
    case dateAsc = "时间最早"
    case amountDesc = "金额最大"
    case amountAsc = "金额最小"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .dateDesc: return "calendar.badge.clock"
        case .dateAsc: return "calendar"
        case .amountDesc: return "arrow.down.circle"
        case .amountAsc: return "arrow.up.circle"
        }
    }

    public var isGroupedByDay: Bool {
        self == .dateDesc || self == .dateAsc
    }
}

public struct LedgerFilter: Equatable, Sendable {
    public var year: Int
    /// 0 means full year.
    public var month: Int
    public var query: String = ""
    public var type: LedgerTypeFilter = .all
    public var accountId: String? = nil
    public var category: String? = nil
    public var sortOrder: LedgerSortOrder = .dateDesc
    /// When true (e.g. viewing all historical pending reimbursements), period year/month filter is bypassed.
    public var ignorePeriod: Bool = false
    var fromDate: String?
    var throughDate: String?
    var minAmount: Double?
    var maxAmount: Double?
    var netCategory = false
    var fromBudget = false

    var activeCount: Int {
        [type != .all, category != nil, accountId != nil, !query.isEmpty,
         ignorePeriod || fromDate != nil || throughDate != nil, minAmount != nil || maxAmount != nil].filter { $0 }.count
    }

    mutating func setDateRange(from: String?, through: String?, crossMonth: Bool) {
        fromDate = from
        throughDate = through
        ignorePeriod = crossMonth
    }

    mutating func selectType(_ next: LedgerTypeFilter) {
        guard type != next else { return }
        if next == .reimbursePending && fromDate == nil && throughDate == nil {
            ignorePeriod = true
        } else if type == .reimbursePending && fromDate == nil && throughDate == nil {
            ignorePeriod = false
        }
        type = next
        netCategory = next == .expense && category != nil
    }

    public init(
        year: Int,
        month: Int,
        query: String = "",
        type: LedgerTypeFilter = .all,
        accountId: String? = nil,
        category: String? = nil,
        sortOrder: LedgerSortOrder = .dateDesc,
        ignorePeriod: Bool = false
    ) {
        self.year = year
        self.month = month
        self.query = query
        self.type = type
        self.accountId = accountId
        self.category = category
        self.sortOrder = sortOrder
        self.ignorePeriod = ignorePeriod
    }
}

public struct DayTransactionGroup: Identifiable, Sendable, Equatable {
    public var id: String { date }
    public let date: String
    public let items: [Transaction]
    public let dayIncome: Double
    public let dayExpense: Double
}

public struct FilteredLedgerResult: Sendable, Equatable {
    public let transactions: [Transaction]
    public let groups: [DayTransactionGroup]
    public let totalIncome: Double
    public let totalExpense: Double
    public let totalTransfer: Double
    public let net: Double
    public let count: Int
}

public struct FlowSourceGroup: Identifiable, Sendable, Equatable {
    public var id: String { source }
    public let source: String
    public let total: Double
    public let fromAccountNames: [String]
    public let allocations: [Allocation]
}

public struct FlowDestinationSummary: Identifiable, Sendable, Equatable {
    public var id: String { accountId }
    public let accountId: String
    public let accountName: String
    public let tint: String
    public let total: Double
}

public struct FlowOverview: Sendable, Equatable {
    public let grandTotal: Double
    public let count: Int
    public let sourceGroups: [FlowSourceGroup]
    public let destinationSummaries: [FlowDestinationSummary]
}

// MARK: - Pure Financial Engine

public enum LedgerCalculator {

    /// Sorts transactions newest-date first, then newest-createdAt first, then numeric/id tiebreaker.
    public static func sortNewestFirst(_ transactions: [Transaction]) -> [Transaction] {
        transactions.sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date > rhs.date
            }
            let lc = lhs.createdAt ?? 0
            let rc = rhs.createdAt ?? 0
            if lc != rc {
                return lc > rc
            }
            return compareIds(lhs.id, rhs.id)
        }
    }

    public static func sortOldestFirst(_ transactions: [Transaction]) -> [Transaction] {
        transactions.sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date < rhs.date
            }
            let lc = lhs.createdAt ?? 0
            let rc = rhs.createdAt ?? 0
            if lc != rc {
                return lc < rc
            }
            return !compareIds(lhs.id, rhs.id)
        }
    }

    public static func sortTransactions(_ transactions: [Transaction], by order: LedgerSortOrder) -> [Transaction] {
        switch order {
        case .dateDesc:
            return sortNewestFirst(transactions)
        case .dateAsc:
            return sortOldestFirst(transactions)
        case .amountDesc:
            return transactions.sorted { lhs, rhs in
                let la = MoneyMath.toCents(lhs.amount)
                let ra = MoneyMath.toCents(rhs.amount)
                if la != ra { return la > ra }
                if lhs.date != rhs.date { return lhs.date > rhs.date }
                return compareIds(lhs.id, rhs.id)
            }
        case .amountAsc:
            return transactions.sorted { lhs, rhs in
                let la = MoneyMath.toCents(lhs.amount)
                let ra = MoneyMath.toCents(rhs.amount)
                if la != ra { return la < ra }
                if lhs.date != rhs.date { return lhs.date > rhs.date }
                return compareIds(lhs.id, rhs.id)
            }
        }
    }

    private static func compareIds(_ a: String, _ b: String) -> Bool {
        // Handle legacy numeric IDs like tx66 vs tx9 naturally.
        if let na = numericSuffix(a), let nb = numericSuffix(b), na != nb {
            return na > nb
        }
        return a > b
    }

    private static func numericSuffix(_ id: String) -> Int? {
        guard id.hasPrefix("tx") || id.hasPrefix("al") else { return nil }
        let rest = id.dropFirst(2)
        guard !rest.isEmpty, rest.allSatisfy(\.isNumber) else { return nil }
        return Int(rest)
    }

    public static func inPeriod(iso: String, year: Int, month: Int) -> Bool {
        guard LedgerDate.year(of: iso) == year else { return false }
        if month == 0 { return true }
        return LedgerDate.month(of: iso) == month
    }

    /// Determines whether a transaction affects actual account balances under a unified date/planned cutoff.
    public static func countsInActualBalance(_ tx: Transaction, asOf: String? = nil, includePlanned: Bool = false) -> Bool {
        guard tx.include else { return false }
        if !includePlanned {
            if tx.isPendingPlanned == true { return false }
            if let asOf, tx.date > asOf { return false }
        }
        return true
    }

    /// Determines whether a transaction counts in statistical income/expense reporting.
    public static func countsInStats(_ tx: Transaction, hidePing: Bool, asOf: String? = nil, includePlanned: Bool = false) -> Bool {
        guard countsInActualBalance(tx, asOf: asOf, includePlanned: includePlanned), tx.balanceOnly != true else { return false }
        if hidePing && tx.isPing { return false }
        return true
    }

    /// Safe vehicle category matching (never matches unrelated "手机维修" via bare "维修").
    public static func isVehicleCategory(_ name: String, customVehicleCategories: [String] = []) -> Bool {
        if customVehicleCategories.contains(name) { return true }
        let keywords = ["汽车", "车贷", "加油", "油费", "车险", "车保", "停车", "过路", "高速", "洗车", "车位", "充电桩", "汽车维修", "汽车保养", "车辆维修", "车辆保养", "修车", "车检", "年检"]
        return keywords.contains { name.contains($0) }
    }

    /// Account balance includes initial balance, all `include == true` income/expense, and transfers.
    /// Balancing entries (平账) always affect real account balances even if `hidePing` is enabled for stats.
    public static func accountBalance(for accountId: String, in doc: LedgerDocument, asOf: String? = nil, includePlanned: Bool = false) -> Double {
        let initialCents = MoneyMath.toCents(doc.account(by: accountId)?.effectiveInitialBalance ?? 0)
        var cents = initialCents
        for tx in doc.transactions where countsInActualBalance(tx, asOf: asOf, includePlanned: includePlanned) {
            let amt = MoneyMath.toCents(tx.amount)
            switch tx.type {
            case .income:
                if tx.accountId == accountId { cents += amt }
            case .expense:
                if tx.accountId == accountId { cents -= amt }
            case .transfer:
                if tx.accountId == accountId { cents -= amt }
                if tx.toAccountId == accountId { cents += amt }
            }
        }
        return MoneyMath.fromCents(cents)
    }

    /// Total net worth across all accounts (initial balances + included incomes - included expenses).
    /// Internal transfers between accounts cancel out automatically.
    public static func netWorth(in doc: LedgerDocument, asOf: String? = nil, includePlanned: Bool = false) -> Double {
        var cents: Int64 = 0
        for account in doc.accounts {
            cents += MoneyMath.toCents(account.effectiveInitialBalance)
        }
        for tx in doc.transactions where countsInActualBalance(tx, asOf: asOf, includePlanned: includePlanned) {
            let amt = MoneyMath.toCents(tx.amount)
            switch tx.type {
            case .income: cents += amt
            case .expense: cents -= amt
            case .transfer: break // neutral to net worth
            }
        }
        return MoneyMath.fromCents(cents)
    }

    /// Returns true if `tx` is a refund/reimbursement offsetting a fixed recurring bill or loan payment (A2).
    public static func isFixedOrLoanOffset(_ tx: Transaction, in doc: LedgerDocument) -> Bool {
        guard tx.isExpenseOffset, let refId = tx.refundForTxId,
              let orig = doc.transactions.first(where: { $0.id == refId }) else {
            return false
        }
        return orig.fixedRule != nil || orig.paymentKey != nil
    }

    /// Monthly living expense (excludes transfers, fixed recurring bills, loan payments, and refunds of fixed/loan bills).
    public static func livingExpense(year: Int, month: Int, in doc: LedgerDocument, asOf: String? = nil, includePlanned: Bool = false) -> Double {
        let hidePing = doc.settings.hidePing
        var cents: Int64 = 0
        for tx in doc.transactions where inPeriod(iso: tx.date, year: year, month: month) {
            guard countsInStats(tx, hidePing: hidePing, asOf: asOf, includePlanned: includePlanned) else { continue }
            guard tx.type != .transfer, tx.fixedRule == nil, tx.paymentKey == nil, !isFixedOrLoanOffset(tx, in: doc) else { continue }
            let amt = MoneyMath.toCents(tx.amount)
            if tx.isExpenseOffset {
                cents -= amt
            } else if tx.type == .expense {
                cents += amt
            }
        }
        return MoneyMath.fromCents(cents)
    }

    public static func availableYears(in doc: LedgerDocument, now: Date = Date()) -> [Int] {
        var set: Set<Int> = [Calendar.current.component(.year, from: now)]
        for tx in doc.transactions {
            let y = LedgerDate.year(of: tx.date)
            if y > 0 { set.insert(y) }
        }
        for al in doc.allocations {
            let y = LedgerDate.year(of: al.date)
            if y > 0 { set.insert(y) }
        }
        return set.sorted(by: >)
    }

    public static func periodTotals(year: Int, month: Int, in doc: LedgerDocument, asOf: String? = nil, includePlanned: Bool = false) -> (income: Double, expense: Double, transfer: Double, rows: [Transaction]) {
        let hidePing = doc.settings.hidePing
        var incCents: Int64 = 0
        var expCents: Int64 = 0
        var trfCents: Int64 = 0
        var rows: [Transaction] = []

        for tx in doc.transactions where inPeriod(iso: tx.date, year: year, month: month) {
            guard countsInStats(tx, hidePing: hidePing, asOf: asOf, includePlanned: includePlanned) else { continue }
            rows.append(tx)
            let amt = MoneyMath.toCents(tx.amount)
            if tx.isExpenseOffset {
                // Refund / reimbursement offsets spending rather than inflating income.
                expCents -= amt
            } else {
                switch tx.type {
                case .income: incCents += amt
                case .expense: expCents += amt
                case .transfer: trfCents += amt
                }
            }
        }
        // Negative net spending represents a refund surplus, never earned income.
        return (
            MoneyMath.fromCents(incCents),
            MoneyMath.fromCents(expCents),
            MoneyMath.fromCents(trfCents),
            rows
        )
    }

    public static func periodSummary(year: Int, month: Int, in doc: LedgerDocument, asOf: String? = nil, includePlanned: Bool = false) -> PeriodSummary {
        let cur = periodTotals(year: year, month: month, in: doc, asOf: asOf, includePlanned: includePlanned)
        let balance = MoneyMath.round2(cur.income - cur.expense)
        let rate: Double? = cur.income > 0 ? (balance / cur.income) * 100.0 : nil

        // Cross-year MoM (Jan compares to Dec of previous year) or YoY (full year compares to previous year).
        let prevCoords: (Int, Int) = month == 0
            ? (year - 1, 0)
            : (month == 1 ? (year - 1, 12) : (year, month - 1))

        let prev = periodTotals(year: prevCoords.0, month: prevCoords.1, in: doc, asOf: asOf, includePlanned: includePlanned)
        let hasPrev = !prev.rows.isEmpty
        let prevBalance = MoneyMath.round2(prev.income - prev.expense)

        return PeriodSummary(
            year: year,
            month: month,
            income: cur.income,
            expense: cur.expense,
            balance: balance,
            transferVolume: cur.transfer,
            savingsRate: rate,
            transactionCount: cur.rows.count,
            incomeDelta: hasPrev ? makeDelta(current: cur.income, previous: prev.income, isExpense: false) : nil,
            expenseDelta: hasPrev ? makeDelta(current: cur.expense, previous: prev.expense, isExpense: true) : nil,
            balanceDelta: hasPrev ? makeDelta(current: balance, previous: prevBalance, isExpense: false) : nil,
            countedTransactions: sortNewestFirst(cur.rows)
        )
    }

    private static func makeDelta(current: Double, previous: Double, isExpense: Bool) -> PeriodDelta {
        if previous == 0 && current == 0 {
            return PeriodDelta(direction: .flat, text: "持平", isFavorable: true)
        }
        if previous == 0 {
            let dir: DeltaDirection = current > 0 ? .up : .down
            let favorable = isExpense ? (dir == .down) : (dir == .up)
            return PeriodDelta(direction: dir, text: "新增", isFavorable: favorable)
        }
        let pct = ((current - previous) / abs(previous)) * 100.0
        let dir: DeltaDirection = pct > 0.05 ? .up : (pct < -0.05 ? .down : .flat)
        let sign = pct >= 0 ? "+" : ""
        let text = dir == .flat ? "持平" : String(format: "%@%.1f%%", sign, pct)
        let favorable: Bool
        switch dir {
        case .flat: favorable = true
        case .up: favorable = !isExpense
        case .down: favorable = isExpense
        }
        return PeriodDelta(direction: dir, text: text, isFavorable: favorable)
    }

    public static func monthlySeries(year: Int, in doc: LedgerDocument, asOf: String? = nil, includePlanned: Bool = false) -> [MonthlyPoint] {
        var income = Array(repeating: Int64(0), count: 13)
        var expense = income
        for t in doc.transactions where countsInStats(t, hidePing: doc.settings.hidePing, asOf: asOf, includePlanned: includePlanned) {
            guard let c = LedgerDate.components(of: t.date), c.year == year else { continue }
            let a = MoneyMath.toCents(t.amount)
            if t.isExpenseOffset { expense[c.month] -= a }
            else if t.type == .income { income[c.month] += a }
            else if t.type == .expense { expense[c.month] += a }
        }
        return (1...12).map { m in
            MonthlyPoint(year:year,month:m,income:MoneyMath.fromCents(income[m]),expense:MoneyMath.fromCents(expense[m]))
        }
    }

    /// Computes exact period statistics for a single account using integer cents, including transfers.
    public static func accountPeriodStats(for accountId: String, year: Int, month: Int, in doc: LedgerDocument, asOf: String? = nil, includePlanned: Bool = false) -> AccountPeriodStats {
        var inc: Int64 = 0
        var exp: Int64 = 0
        var trfIn: Int64 = 0
        var trfOut: Int64 = 0
        for tx in doc.transactions where countsInActualBalance(tx, asOf: asOf, includePlanned: includePlanned) && inPeriod(iso: tx.date, year: year, month: month) {
            let amt = MoneyMath.toCents(tx.amount)
            switch tx.type {
            case .income:
                if tx.accountId == accountId { inc += amt }
            case .expense:
                if tx.accountId == accountId { exp += amt }
            case .transfer:
                if tx.accountId == accountId { trfOut += amt }
                if tx.toAccountId == accountId { trfIn += amt }
            }
        }
        return AccountPeriodStats(
            income: MoneyMath.fromCents(inc),
            expense: MoneyMath.fromCents(exp),
            transferIn: MoneyMath.fromCents(trfIn),
            transferOut: MoneyMath.fromCents(trfOut)
        )
    }

    /// Computes end-of-month cumulative net worth series over the requested trailing months (default 12 months).
    public static func netWorthSeries(endingYear: Int, endingMonth: Int, months count: Int = 12, in doc: LedgerDocument, asOf: String? = nil, includePlanned: Bool = false) -> [NetWorthPoint] {
        let endM = endingMonth == 0 ? 12 : endingMonth
        let baseInitialCents = doc.accounts.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.effectiveInitialBalance) }

        var coords: [(year: Int, month: Int)] = []
        let endTotal = endingYear * 12 + (endM - 1)
        for offset in stride(from: count - 1, through: 0, by: -1) {
            let t = endTotal - offset
            let y = t / 12
            let m = (t % 12) + 1
            coords.append((y, m))
        }

        // Pre-bucket net cashflow (income - expense) by (year, month).
        var monthlyDelta: [Int: Int64] = [:]
        var priorCents: Int64 = baseInitialCents
        let firstKey = coords.first.map { $0.year * 12 + ($0.month - 1) } ?? 0

        for tx in doc.transactions where countsInActualBalance(tx, asOf: asOf, includePlanned: includePlanned) {
            let y = LedgerDate.year(of: tx.date)
            let m = LedgerDate.month(of: tx.date)
            guard y > 0 && m > 0 else { continue }
            let delta: Int64
            switch tx.type {
            case .income: delta = MoneyMath.toCents(tx.amount)
            case .expense: delta = -MoneyMath.toCents(tx.amount)
            case .transfer: continue
            }
            let key = y * 12 + (m - 1)
            if key < firstKey {
                priorCents += delta
            } else {
                monthlyDelta[key, default: 0] += delta
            }
        }

        var running = priorCents
        return coords.map { coord in
            let key = coord.year * 12 + (coord.month - 1)
            running += monthlyDelta[key] ?? 0
            let label = coord.month == 1 ? "\(coord.year % 100)/1月" : "\(coord.month)月"
            return NetWorthPoint(year: coord.year, month: coord.month, label: label, netWorth: MoneyMath.fromCents(running))
        }
    }

    /// Computes credit card limit utilization and days remaining until next statement & repayment due dates.
    public static func creditCardInfo(for account: Account, in doc: LedgerDocument, now: Date = Date(), calendar: Calendar = .current) -> CreditCardInfo? {
        guard account.hasCreditCardMeta else { return nil }
        let bal = accountBalance(for: account.id, in: doc, asOf: LedgerDate.todayISO(now: now, calendar: calendar))
        let used = MoneyMath.round2(max(0, -bal))
        let limit = account.creditLimit
        let available = limit.map { MoneyMath.round2(max(0, $0 - used)) }
        let ratio = (limit ?? 0) > 0 ? used / (limit ?? 1) : 0
        let daysStmt = account.statementDay.map { daysUntil(dayOfMonth: $0, from: now, calendar: calendar) }
        let daysDue = account.dueDay.map { daysUntil(dayOfMonth: $0, from: now, calendar: calendar) }
        return CreditCardInfo(
            usedAmount: used,
            creditLimit: limit,
            availableCredit: available,
            utilizationRatio: ratio,
            statementDay: account.statementDay,
            dueDay: account.dueDay,
            daysUntilStatement: daysStmt,
            daysUntilDue: daysDue
        )
    }

    public static func daysUntil(dayOfMonth: Int, from now: Date = Date(), calendar: Calendar = .current) -> Int {
        let today = calendar.startOfDay(for: now)
        let y = calendar.component(.year, from: today)
        let m = calendar.component(.month, from: today)
        let d = calendar.component(.day, from: today)
        let curTarget = min(max(1, dayOfMonth), LedgerDate.daysInMonth(year: y, month: m, calendar: calendar))
        if d <= curTarget {
            return curTarget - d
        }
        let nextY = m == 12 ? y + 1 : y
        let nextM = m == 12 ? 1 : m + 1
        let nextTarget = min(max(1, dayOfMonth), LedgerDate.daysInMonth(year: nextY, month: nextM, calendar: calendar))
        var comps = DateComponents()
        comps.year = nextY
        comps.month = nextM
        comps.day = nextTarget
        guard let targetDate = calendar.date(from: comps) else { return 0 }
        return max(0, calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: targetDate)).day ?? 0)
    }

    /// Returns all currently un-reimbursed expenses across the entire ledger (newest first).
    public static func pendingReimbursements(in doc: LedgerDocument, asOf: String? = nil) -> (count: Int, total: Double, items: [Transaction]) {
        let credits = SettlementIndex(ledger: doc, asOf: asOf)
        var total: Int64 = 0
        var pending = [Transaction]()
        for tx in doc.transactions where tx.reimburseStatus != nil && countsInStats(tx, hidePing: doc.settings.hidePing, asOf: asOf) {
            let display = credits.display(tx)
            if display.isReimbursePending {
                pending.append(display)
                total += max(0, MoneyMath.toCents(tx.amount) - MoneyMath.toCents(display.reimbursedAmount ?? 0))
            }
        }
        return (pending.count, MoneyMath.fromCents(total), sortNewestFirst(pending))
    }

    public static func categoryBreakdown(rows: [Transaction], type: TransactionType) -> [CategorySlice] {
        var totals: [String: Int64] = [:]
        var counts: [String: Int] = [:]

        if type == .expense {
            for tx in rows {
                if tx.type == .expense {
                    let amt = MoneyMath.toCents(tx.amount)
                    totals[tx.category, default: 0] += amt
                    counts[tx.category, default: 0] += 1
                } else if tx.isExpenseOffset, let offsetCat = tx.offsetExpenseCategory {
                    totals[offsetCat, default: 0] -= MoneyMath.toCents(tx.amount)
                }
            }
        } else if type == .income {
            for tx in rows where tx.type == .income && !tx.isExpenseOffset {
                let amt = MoneyMath.toCents(tx.amount)
                totals[tx.category, default: 0] += amt
                counts[tx.category, default: 0] += 1
            }
        } else {
            for tx in rows where tx.type == type {
                let amt = MoneyMath.toCents(tx.amount)
                totals[tx.category, default: 0] += amt
                counts[tx.category, default: 0] += 1
            }
        }

        let positive = totals.filter { $0.value > 0 }
        let grand = positive.values.reduce(Int64(0), +)
        guard grand > 0 else { return [] }
        return positive
            .map { key, cents in
                CategorySlice(
                    name: key,
                    amount: MoneyMath.fromCents(cents),
                    share: Double(cents) / Double(grand),
                    count: counts[key] ?? 0
                )
            }
            .sorted { $0.amount > $1.amount }
    }

    /// Full gross / refund / net category table (includes negative net-refund categories).
    public static func categoryNetBreakdown(rows: [Transaction]) -> [CategoryNetRow] {
        var gross: [String: Int64] = [:]
        var refunds: [String: Int64] = [:]
        var counts: [String: Int] = [:]
        var keys: Set<String> = []

        for tx in rows {
            if tx.type == .expense {
                gross[tx.category, default: 0] += MoneyMath.toCents(tx.amount)
                counts[tx.category, default: 0] += 1
                keys.insert(tx.category)
            } else if tx.isExpenseOffset, let offsetCat = tx.offsetExpenseCategory {
                refunds[offsetCat, default: 0] += MoneyMath.toCents(tx.amount)
                counts[offsetCat, default: 0] += 1
                keys.insert(offsetCat)
            }
        }
        return keys.map { cat in
            let g = gross[cat] ?? 0
            let r = refunds[cat] ?? 0
            return CategoryNetRow(
                name: cat,
                grossExpense: MoneyMath.fromCents(g),
                refundOffset: MoneyMath.fromCents(r),
                netExpense: MoneyMath.fromCents(g - r),
                count: counts[cat] ?? 0
            )
        }.sorted { lhs, rhs in
            if lhs.netExpense != rhs.netExpense { return lhs.netExpense > rhs.netExpense }
            return lhs.name < rhs.name
        }
    }

    public static func budgetOverview(year: Int, month: Int, in doc: LedgerDocument, now: Date = Date(), asOf: String? = nil, includePlanned: Bool = false) -> BudgetOverview {
        let cur = periodTotals(year: year, month: month, in: doc, asOf: asOf, includePlanned: includePlanned)
        var spentByCat: [String: Int64] = [:]
        for tx in cur.rows {
            if tx.type == .expense {
                spentByCat[tx.category, default: 0] += MoneyMath.toCents(tx.amount)
            } else if tx.isExpenseOffset, let offsetCat = tx.offsetExpenseCategory {
                spentByCat[offsetCat, default: 0] -= MoneyMath.toCents(tx.amount)
            }
        }

        let months = month == 0 ? Array(1...12) : [month]
        let keys = months.map { String(format: "%04d-%02d", year,$0) }
        var seen: Set<String> = []
        var items: [CategoryBudgetItem] = []

        for cat in doc.expenseCategories {
            seen.insert(cat.name)
            let netCents = max(Int64(0), spentByCat[cat.name] ?? 0)
            let spent = MoneyMath.fromCents(netCents)
            let budget = MoneyMath.round2(keys.reduce(0.0) { $0 + (doc.plan.byCategory[$1]?[cat.name] ?? cat.budget) })
            if spent > 0 || budget > 0 {
                items.append(CategoryBudgetItem(name: cat.name, spent: spent, budget: budget))
            }
        }
        // Include expenses or per-month overrides whose category was removed from settings.
        var extraNames = Set(spentByCat.keys)
        for key in keys {
            if let overrides = doc.plan.byCategory[key] {
                extraNames.formUnion(overrides.keys)
            }
        }
        extraNames.subtract(seen)
        for name in extraNames {
            let netCents = max(Int64(0), spentByCat[name] ?? 0)
            let spent = MoneyMath.fromCents(netCents)
            let budget = MoneyMath.round2(keys.reduce(0.0) { $0 + (doc.plan.byCategory[$1]?[name] ?? 0) })
            if spent > 0 || budget > 0 {
                items.append(CategoryBudgetItem(name: name, spent: spent, budget: budget))
            }
        }

        items.sort { lhs, rhs in
            let lhsHasBudget = lhs.budget > 0
            let rhsHasBudget = rhs.budget > 0
            if lhsHasBudget != rhsHasBudget { return lhsHasBudget }
            if lhs.ratio != rhs.ratio { return lhs.ratio > rhs.ratio }
            return lhs.spent > rhs.spent
        }

        let categoryBudgetSumCents = items.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.budget) }
        let categoryBudgetSum = MoneyMath.fromCents(categoryBudgetSumCents)
        let usesCustomTotalBudget = keys.contains {
            (doc.plan.monthly[$0] ?? doc.settings.monthlyTotalBudget ?? 0) > 0
        }
        let baseBudget = MoneyMath.round2(keys.reduce(0.0) { $0 + doc.monthLimit($1) })
        var rolloverAmount = 0.0
        if doc.plan.rollover && month > 0 {
            let y = month == 1 ? year - 1 : year
            let m = month == 1 ? 12 : month - 1
            let prev = periodTotals(year: y, month: m, in: doc, asOf: asOf, includePlanned: includePlanned)
            if !prev.rows.isEmpty {
                let limit = doc.monthLimit(String(format: "%04d-%02d", y,m))
                rolloverAmount = MoneyMath.round2(max(0, limit - max(0, prev.expense)))
            }
        }
        let totalBudget = MoneyMath.round2(baseBudget + rolloverAmount)
        let totalSpent = cur.expense
        let remaining = MoneyMath.round2(totalBudget - totalSpent)
        let ratio = totalBudget > 0 ? max(0, totalSpent / totalBudget) : 0

        // Calculate daily allowance only when viewing the current active month.
        let cal = Calendar.current
        let nowYear = cal.component(.year, from: now)
        let nowMonth = cal.component(.month, from: now)
        let nowDay = cal.component(.day, from: now)

        var dailyAllowance: Double? = nil
        var daysRemaining: Int? = nil
        if month == nowMonth && year == nowYear && totalBudget > 0 {
            let totalDays = LedgerDate.daysInMonth(year: year, month: month, calendar: cal)
            let left = max(1, totalDays - nowDay + 1)
            daysRemaining = left
            dailyAllowance = MoneyMath.round2(max(0, remaining) / Double(left))
        }

        return BudgetOverview(
            totalBudget: totalBudget,
            baseBudget: baseBudget,
            rolloverAmount: rolloverAmount,
            categoryBudgetSum: categoryBudgetSum,
            usesCustomTotalBudget: usesCustomTotalBudget,
            totalSpent: totalSpent,
            remaining: remaining,
            ratio: ratio,
            dailyAllowance: dailyAllowance,
            daysRemaining: daysRemaining,
            items: items
        )
    }

    public static func filteredLedger(doc: LedgerDocument, filter: LedgerFilter, asOf: String? = nil) -> FilteredLedgerResult {
        let credits = (filter.type == .reimbursePending || filter.type == .refund) ? SettlementIndex(ledger: doc, asOf: asOf) : nil
        let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let accountNames = Dictionary(uniqueKeysWithValues: doc.accounts.map { ($0.id, $0.name.lowercased()) })

        let matched = doc.transactions.filter { tx in
            if let lo = filter.fromDate, tx.date < lo { return false }
            if let hi = filter.throughDate, tx.date > hi { return false }
            if let low = filter.minAmount, tx.amount < low { return false }
            if let high = filter.maxAmount, tx.amount > high { return false }
            if !filter.ignorePeriod {
                guard inPeriod(iso: tx.date, year: filter.year, month: filter.month) else { return false }
            }
            switch filter.type {
            case .all: break
            case .expense: guard tx.type == .expense || (filter.netCategory && tx.isExpenseOffset) else { return false }
            case .income: guard tx.type == .income && (!filter.netCategory || !tx.isExpenseOffset) else { return false }
            case .transfer: guard tx.type == .transfer else { return false }
            case .reimbursePending:
                guard countsInStats(tx, hidePing: doc.settings.hidePing, asOf: asOf),
                      credits?.display(tx).isReimbursePending == true else { return false }
            case .refund: guard tx.isExpenseOffset || credits?.display(tx).isReimbursed == true else { return false }
            case .ping: guard tx.isPing else { return false }
            case .excluded: guard !tx.include else { return false }
            }
            if let accId = filter.accountId {
                guard tx.accountId == accId || tx.toAccountId == accId else { return false }
            }
            if let cat = filter.category {
                guard tx.category == cat || tx.offsetExpenseCategory == cat else { return false }
            }
            if !q.isEmpty {
                let accName = accountNames[tx.accountId] ?? ""
                let toName = tx.toAccountId.flatMap { accountNames[$0] } ?? ""
                let offset = tx.offsetExpenseCategory?.lowercased() ?? ""
                let reimb = tx.reimburseStatus?.title ?? ""
                let haystack = "\(tx.category.lowercased()) \(tx.note.lowercased()) \(accName) \(toName) \(offset) \(reimb) \(tx.amount) \(tx.date)"
                if !haystack.contains(q) { return false }
            }
            return true
        }

        let sorted = sortTransactions(matched, by: filter.sortOrder)
        var incCents: Int64 = 0
        var expCents: Int64 = 0
        var trfCents: Int64 = 0

        var groups: [DayTransactionGroup] = []
        var currentDate: String? = nil
        var currentItems: [Transaction] = []
        var dayInc: Int64 = 0
        var dayExp: Int64 = 0

        func flushGroup() {
            guard let d = currentDate, !currentItems.isEmpty else { return }
            groups.append(DayTransactionGroup(
                date: d,
                items: currentItems,
                dayIncome: MoneyMath.fromCents(dayInc),
                dayExpense: MoneyMath.fromCents(dayExp)
            ))
        }

        for tx in sorted {
            let amt = MoneyMath.toCents(tx.amount)
            let counted = countsInStats(tx, hidePing: doc.settings.hidePing, asOf: asOf)
            if counted {
                if tx.isExpenseOffset {
                    expCents -= amt
                } else {
                    switch tx.type {
                    case .income: incCents += amt
                    case .expense: expCents += amt
                    case .transfer: trfCents += amt
                    }
                }
            }
            if filter.sortOrder.isGroupedByDay {
                if tx.date != currentDate {
                    flushGroup()
                    currentDate = tx.date
                    currentItems = []
                    dayInc = 0
                    dayExp = 0
                }
                currentItems.append(tx)
                if counted {
                    if tx.isExpenseOffset {
                        dayExp -= amt
                    } else if tx.type == .income {
                        dayInc += amt
                    } else if tx.type == .expense {
                        dayExp += amt
                    }
                }
            }
        }
        if filter.sortOrder.isGroupedByDay {
            flushGroup()
        }

        // Negative net spending represents a refund surplus, never earned income.

        let totalIncome = MoneyMath.fromCents(incCents)
        let totalExpense = MoneyMath.fromCents(expCents)
        return FilteredLedgerResult(
            transactions: sorted,
            groups: groups,
            totalIncome: totalIncome,
            totalExpense: totalExpense,
            totalTransfer: MoneyMath.fromCents(trfCents),
            net: MoneyMath.round2(totalIncome - totalExpense),
            count: sorted.count
        )
    }

    public static func flowOverview(year: Int, month: Int, in doc: LedgerDocument) -> FlowOverview {
        let rows = doc.allocations
            .filter { $0.draft != true && inPeriod(iso: $0.date, year: year, month: month) }
            .sorted { lhs, rhs in
                if lhs.date != rhs.date { return lhs.date > rhs.date }
                return (lhs.createdAt ?? 0) > (rhs.createdAt ?? 0)
            }
        guard !rows.isEmpty else {
            return FlowOverview(grandTotal: 0, count: 0, sourceGroups: [], destinationSummaries: [])
        }

        let sourceOrder = ["工资", "绩效", "奖金", "其他", "储蓄"]
        var bySource: [String: [Allocation]] = [:]
        var byDest: [String: Int64] = [:]
        var grandCents: Int64 = 0

        for al in rows {
            let src = al.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未注明" : al.source
            bySource[src, default: []].append(al)
            let amt = MoneyMath.toCents(al.amount)
            byDest[al.toAccountId, default: 0] += amt
            grandCents += amt
        }

        let sortedSources = bySource.keys.sorted { a, b in
            let ia = sourceOrder.firstIndex(of: a)
            let ib = sourceOrder.firstIndex(of: b)
            switch (ia, ib) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.localizedCompare(b) == .orderedAscending
            }
        }

        let sourceGroups: [FlowSourceGroup] = sortedSources.map { src in
            let list = bySource[src] ?? []
            let cents = list.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
            var fromNames: [String] = []
            for al in list {
                let name = doc.account(by: al.fromAccountId)?.name ?? "未知账户"
                if !fromNames.contains(name) { fromNames.append(name) }
            }
            return FlowSourceGroup(source: src, total: MoneyMath.fromCents(cents), fromAccountNames: fromNames, allocations: list)
        }

        let accountIndex = Dictionary(uniqueKeysWithValues: doc.accounts.enumerated().map { ($1.id, $0) })
        let destSummaries: [FlowDestinationSummary] = byDest
            .map { id, cents in
                let acc = doc.account(by: id)
                return FlowDestinationSummary(
                    accountId: id,
                    accountName: acc?.name ?? "未知账户",
                    tint: acc?.tint ?? "#8e8e93",
                    total: MoneyMath.fromCents(cents)
                )
            }
            .sorted { (accountIndex[$0.accountId] ?? 999) < (accountIndex[$1.accountId] ?? 999) }

        return FlowOverview(
            grandTotal: MoneyMath.fromCents(grandCents),
            count: rows.count,
            sourceGroups: sourceGroups,
            destinationSummaries: destSummaries
        )
    }

    public static func frequentCategories(for type: TransactionType, in doc: LedgerDocument) -> [String] {
        let base: [String] = switch type {
        case .income: doc.incomeCategories
        case .expense: doc.expenseCategories.map(\.name)
        case .transfer: ["账户转账", "信用卡还款", "储蓄划转"]
        }
        var freq: [String: Int] = [:]
        for tx in doc.transactions where tx.type == type {
            freq[tx.category, default: 0] += 1
        }
        return base.sorted { lhs, rhs in
            let fl = freq[lhs] ?? 0
            let fr = freq[rhs] ?? 0
            if fl != fr { return fl > fr }
            return (base.firstIndex(of: lhs) ?? 0) < (base.firstIndex(of: rhs) ?? 0)
        }
    }

    public static func frequentNotes(for category: String, type: TransactionType, in doc: LedgerDocument, limit: Int = 6) -> [String] {
        var freq: [String: Int] = [:]
        for tx in doc.transactions where tx.type == type && (category.isEmpty || tx.category == category) {
            let note = tx.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty {
                freq[note, default: 0] += 1
            }
        }
        return freq.sorted { $0.value > $1.value }.prefix(limit).map(\.key)
    }

    public static func pendingRecurringRules(in doc: LedgerDocument, now: Date = Date()) -> [RecurringRule] {
        let cal = Calendar.current
        let y = cal.component(.year, from: now)
        let m = cal.component(.month, from: now)
        let ym = String(format: "%04d-%02d", y, m)
        let day = cal.component(.day, from: now)
        let last = cal.range(of: .day, in: .month, for: now)?.count ?? 28
        let prevY = m == 1 ? y - 1 : y
        let prevM = m == 1 ? 12 : m - 1
        let priorYM = String(format: "%04d-%02d", prevY, prevM)

        return doc.recurringRules
            .filter { rule in
                guard rule.enabled else { return false }
                let dueThisMonth = min(rule.dayOfMonth, last) <= day && !rule.isHandled(in: ym) && (rule.createdMonth == nil || rule.createdMonth! <= ym)
                let overduePrior = !rule.isHandled(in: priorYM) && (
                    (rule.createdMonth != nil && rule.createdMonth! <= priorYM) ||
                    rule.periodStatus(for: priorYM) == .overdue ||
                    rule.periodStatus(for: priorYM) == .pending
                )
                return dueThisMonth || overduePrior
            }
            .sorted { $0.dayOfMonth < $1.dayOfMonth }
    }

    public static func goalProgress(for goal: SavingsGoal, in doc: LedgerDocument, asOf: String = LedgerDate.todayISO()) -> (current: Double, ratio: Double, remaining: Double) {
        let current: Double
        if let accountId = goal.accountId, !accountId.isEmpty {
            current = accountBalance(for: accountId, in: doc, asOf: asOf)
        } else {
            if goal.savingsAccountsOnly == true {
                current = MoneyMath.round2(doc.activeAccounts.filter { $0.savingsOnly == true }.reduce(0) {
                    $0 + accountBalance(for: $1.id, in: doc, asOf: asOf)
                })
            } else {
                current = netWorth(in: doc, asOf: asOf)
            }
        }
        let ratio = goal.target > 0 ? max(0, current / goal.target) : 0
        let remaining = MoneyMath.round2(max(0, goal.target - current))
        return (current, ratio, remaining)
    }
}


public enum LoanLinkRejection: Equatable, Sendable {
    case notExpense
    case wrongAccount
    case amountMismatch
    case futureOrPlanned
    case excludedOrBalanceOnlyOrPing
    case alreadyLinkedToLoan
    case alreadyLinkedToRecurring
    case alreadyLinkedToAllocation
    case hasReimburseOrRefund(String)

    public var message: String {
        switch self {
        case .notExpense: return "仅支持关联支出类流水"
        case .wrongAccount: return "扣款账户与贷款计划不一致"
        case .amountMismatch: return "流水金额与本期应还金额不一致（按分核对）"
        case .futureOrPlanned: return "仅支持已到期发生且非未来计划的实记支出"
        case .excludedOrBalanceOnlyOrPing: return "备忘、仅影响余额或平账记录不可作为贷款还款关联"
        case .alreadyLinkedToLoan: return "该流水已关联其他贷款期次"
        case .alreadyLinkedToRecurring: return "该流水已关联固定账单，不可重复绑定"
        case .alreadyLinkedToAllocation: return "该流水已关联资金分配"
        case .hasReimburseOrRefund(let reason): return reason
        }
    }
}

extension LedgerCalculator {
    static func canLinkBill(_ tx: Transaction, to rule: RecurringRule, month: String, today: String) -> Bool {
        guard LedgerDate.yearMonth(of: tx.date) == month,
              countsInStats(tx, hidePing: true, asOf: today),
              tx.fixedRule == nil, tx.paymentKey == nil, tx.sourceAllocation == nil,
              !tx.isExpenseOffset, tx.type == rule.type, tx.accountId == rule.accountId,
              tx.type != .transfer || tx.toAccountId == rule.toAccountId,
              MoneyMath.toCents(tx.amount) == MoneyMath.toCents(rule.amount) else { return false }
        return true
    }

    static func loanLinkRejection(
        for tx: Transaction,
        loan: Loan,
        installmentCents: Int64,
        in doc: LedgerDocument,
        today: String
    ) -> LoanLinkRejection? {
        guard tx.type == .expense else { return .notExpense }
        guard tx.accountId == loan.account else { return .wrongAccount }
        guard MoneyMath.toCents(tx.amount) == installmentCents else { return .amountMismatch }
        guard tx.date <= today, tx.isPendingPlanned != true else { return .futureOrPlanned }
        guard tx.include, tx.balanceOnly != true, !tx.isPing else { return .excludedOrBalanceOnlyOrPing }
        guard tx.paymentKey == nil else { return .alreadyLinkedToLoan }
        guard tx.fixedRule == nil else { return .alreadyLinkedToRecurring }
        guard tx.sourceAllocation == nil else { return .alreadyLinkedToAllocation }
        if tx.isExpenseOffset || tx.refundForTxId != nil {
            return .hasReimburseOrRefund("该记录属于退款或冲抵流水，不可关联贷款期次")
        }
        if tx.reimburseStatus != nil {
            return .hasReimburseOrRefund("该支出带有报销状态标记，请先取消报销标记后再关联贷款")
        }
        if doc.settledCents(tx.id) > 0 || doc.transactions.contains(where: { $0.refundForTxId == tx.id }) {
            return .hasReimburseOrRefund("该支出存在关联退款或报销回款，关联贷款会改变退款归属口径，请先处理相关退款")
        }
        return nil
    }

    static func dayDistance(from dateA: String, to dateB: String) -> Int? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        guard let a = LedgerDate.date(from: dateA, calendar: cal),
              let b = LedgerDate.date(from: dateB, calendar: cal) else { return nil }
        return cal.dateComponents([.day], from: a, to: b).day
    }

    static func dateDifferenceLabel(actualDate: String, plannedDate: String) -> String {
        guard let diff = dayDistance(from: plannedDate, to: actualDate) else { return actualDate }
        if diff == 0 { return "与计划日一致" }
        if diff < 0 { return "比计划日早 \(-diff) 天" }
        return "比计划日晚 \(diff) 天"
    }

    static func candidateLoanTransactions(
        for loan: Loan,
        installment: PlanResult.Instalment,
        in doc: LedgerDocument,
        today: String
    ) -> [Transaction] {
        let eligible = doc.transactions.filter { tx in
            loanLinkRejection(for: tx, loan: loan, installmentCents: installment.cents, in: doc, today: today) == nil
        }
        return eligible.sorted { a, b in
            let da = abs(dayDistance(from: installment.date, to: a.date) ?? 9999)
            let db = abs(dayDistance(from: installment.date, to: b.date) ?? 9999)
            if da != db { return da < db }
            if a.date != b.date { return a.date > b.date }
            return (a.createdAt ?? 0) > (b.createdAt ?? 0)
        }
    }

    /// Returns eligible same-account same-amount ordinary expenses close to `installment.date` (same month or ±15 days) that may already represent this repayment.
    static func probableDuplicateLoanExpenses(
        for loan: Loan,
        installment: PlanResult.Instalment,
        in doc: LedgerDocument,
        today: String
    ) -> [Transaction] {
        let plannedYM = String(installment.date.prefix(7))
        return candidateLoanTransactions(for: loan, installment: installment, in: doc, today: today).filter { tx in
            if String(tx.date.prefix(7)) == plannedYM { return true }
            if let dist = dayDistance(from: installment.date, to: tx.date), abs(dist) <= 15 { return true }
            return false
        }
    }

    /// Same-account, same-amount nearby expenses that are blocked from linking, together with user-readable explanations.
    static func blockedLoanCandidates(
        for loan: Loan,
        installment: PlanResult.Instalment,
        in doc: LedgerDocument,
        today: String
    ) -> [(tx: Transaction, reason: String)] {
        let plannedYM = String(installment.date.prefix(7))
        return doc.transactions.compactMap { tx -> (Transaction, String)? in
            guard tx.type == .expense,
                  tx.accountId == loan.account,
                  MoneyMath.toCents(tx.amount) == installment.cents else { return nil }
            let near = String(tx.date.prefix(7)) == plannedYM
                || (dayDistance(from: installment.date, to: tx.date).map { abs($0) <= 31 } ?? false)
            guard near else { return nil }
            guard let rejection = loanLinkRejection(for: tx, loan: loan, installmentCents: installment.cents, in: doc, today: today) else {
                return nil
            }
            return (tx, rejection.message)
        }
    }

    static func chartEnd(year: Int, month: Int, today: String) -> Int {
        let currentYear = LedgerDate.year(of: today)
        if year > currentYear { return 0 }
        let last = year == currentYear ? LedgerDate.month(of: today) : 12
        if month == 0 { return last }
        return month <= last ? month : 0
    }

    static func dashboardRecent(in doc: LedgerDocument, year: Int, month: Int, today: String) -> [Transaction] {
        let rows = doc.transactions.filter {
            $0.date <= today && $0.isPendingPlanned != true && inPeriod(iso: $0.date, year: year, month: month)
        }
        return Array(sortNewestFirst(rows).prefix(5))
    }
}

// Receives only rows in periodSummary. Amount calculations stay in integer cents.
struct DashboardMetrics {
    struct Item: Identifiable {
        let transaction: Transaction
        let cents: Int64
        var id: String { transaction.id }
    }

    let biggest: [Item]
    let pending: [Item]
    let pendingTotal: Int64
    let expenseDays: Int
    let peak: (day: String, cents: Int64)?
    let elapsed: Int
    let dailyNet: Double?

    init(summary: PeriodSummary, today: String, ledger: LedgerDocument) {
        var refunds = [String: Int64]()
        var dayTotals = [String: Int64]()
        var expenseDates = Set<String>()
        var waiting = [Item]()
        let rows = summary.countedTransactions
        for tx in rows {
            let amount = MoneyMath.toCents(tx.amount)
            if tx.isExpenseOffset {
                dayTotals[tx.date, default: 0] -= amount
                if let original = tx.refundForTxId { refunds[original, default: 0] += amount }
            } else if tx.type == .expense {
                expenseDates.insert(tx.date)
                dayTotals[tx.date, default: 0] += amount
            }
        }
        var ranked = [Item]()
        // Review the current settlement of expenses originating in this period,
        // including later receipts through today, never a future planned payment.
        let credits = rows.contains(where: { $0.reimburseStatus != nil }) ? SettlementIndex(ledger: ledger, asOf: today) : nil
        for tx in rows where tx.type == .expense {
            let gross = MoneyMath.toCents(tx.amount)
            let linked = refunds[tx.id] ?? 0
            let net = gross - linked
            if net > 0 { ranked.append(Item(transaction: tx, cents: net)) }
            if let display = credits?.display(tx), display.isReimbursePending {
                let settled = MoneyMath.toCents(display.reimbursedAmount ?? 0)
                let due = gross - settled
                if due > 0 { waiting.append(Item(transaction: tx, cents: due)) }
            }
        }
        ranked.sort {
            if $0.cents != $1.cents { return $0.cents > $1.cents }
            if $0.transaction.date != $1.transaction.date { return $0.transaction.date > $1.transaction.date }
            return $0.id < $1.id
        }
        biggest = Array(ranked.prefix(3))
        pending = waiting
        pendingTotal = waiting.reduce(Int64(0)) { $0 + $1.cents }
        expenseDays = expenseDates.count
        peak = dayTotals.filter { $0.value > 0 }.max {
            $0.value == $1.value ? $0.key < $1.key : $0.value < $1.value
        }.map { (day: $0.key, cents: $0.value) }

        let calendar = Calendar(identifier: .gregorian)
        let firstMonth = max(1, summary.month)
        let first = String(format: "%04d-%02d-01", summary.year, firstMonth)
        var days = 0
        if let start = LedgerDate.date(from: first, calendar: calendar),
           let current = LedgerDate.date(from: today, calendar: calendar),
           let next = calendar.date(byAdding: .month, value: summary.month == 0 ? 12 : 1, to: start),
           let tomorrow = calendar.date(byAdding: .day, value: 1, to: current) {
            days = max(0, calendar.dateComponents([.day], from: start, to: min(tomorrow, next)).day ?? 0)
        }
        elapsed = days
        dailyNet = days > 0 ? MoneyMath.round2(summary.expense / Double(days)) : nil
    }
}


// Read-time only. A future linked receipt still reserves its share of the original
// amount for validation but does not count as received in actual totals or badges.
struct SettlementIndex {
    private var paid: [String: Int64] = [:]

    init(ledger: LedgerDocument, asOf: String?) {
        for tx in ledger.transactions where tx.isExpenseOffset {
            guard let id = tx.refundForTxId else { continue }
            let counts = LedgerCalculator.countsInStats(tx, hidePing: ledger.settings.hidePing, asOf: asOf)
            paid[id, default: 0] += counts ? MoneyMath.toCents(tx.amount) : 0
        }
    }

    func display(_ tx: Transaction) -> Transaction {
        guard tx.type == .expense, let cents = paid[tx.id] else { return tx }
        var display = tx
        display.reimbursedAmount = cents == 0 ? nil : MoneyMath.fromCents(cents)
        if tx.reimburseStatus != nil {
            display.reimburseStatus = cents >= MoneyMath.toCents(tx.amount) ? .reimbursed : .pending
        }
        return display
    }

    func unsettledCents(_ tx: Transaction) -> Int64 {
        max(0, MoneyMath.toCents(tx.amount) - (paid[tx.id] ?? 0))
    }
}
