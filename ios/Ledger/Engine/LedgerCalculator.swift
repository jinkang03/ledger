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

public struct CategoryBudgetItem: Identifiable, Sendable, Equatable {
    public var id: String { name }
    public let name: String
    public let spent: Double
    public let budget: Double
    public var ratio: Double { budget > 0 ? spent / budget : (spent > 0 ? 1.0 : 0.0) }
    public var percent: Int { budget > 0 ? Int((spent / budget * 100).rounded()) : 0 }
    public var isOver: Bool { (budget > 0 && spent >= budget) || (budget == 0 && spent > 0) }
    public var isWarning: Bool { budget > 0 && ratio >= 0.8 && !isOver }
}

public struct BudgetOverview: Sendable, Equatable {
    public let totalBudget: Double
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

    /// Determines whether a transaction counts in statistical income/expense reporting.
    public static func countsInStats(_ tx: Transaction, hidePing: Bool) -> Bool {
        guard tx.include else { return false }
        if hidePing && tx.isPing { return false }
        return true
    }

    /// Account balance includes initial balance, all `include == true` income/expense, and transfers.
    /// Balancing entries (平账) always affect real account balances even if `hidePing` is enabled for stats.
    public static func accountBalance(for accountId: String, in doc: LedgerDocument) -> Double {
        let initialCents = MoneyMath.toCents(doc.account(by: accountId)?.effectiveInitialBalance ?? 0)
        var cents = initialCents
        for tx in doc.transactions where tx.include {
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
    public static func netWorth(in doc: LedgerDocument) -> Double {
        var cents: Int64 = 0
        for account in doc.accounts {
            cents += MoneyMath.toCents(account.effectiveInitialBalance)
        }
        for tx in doc.transactions where tx.include {
            let amt = MoneyMath.toCents(tx.amount)
            switch tx.type {
            case .income: cents += amt
            case .expense: cents -= amt
            case .transfer: break // neutral to net worth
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

    public static func periodTotals(year: Int, month: Int, in doc: LedgerDocument) -> (income: Double, expense: Double, transfer: Double, rows: [Transaction]) {
        let hidePing = doc.settings.hidePing
        var incCents: Int64 = 0
        var expCents: Int64 = 0
        var trfCents: Int64 = 0
        var rows: [Transaction] = []

        for tx in doc.transactions where inPeriod(iso: tx.date, year: year, month: month) {
            guard countsInStats(tx, hidePing: hidePing) else { continue }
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
        // Prevent negative chart expense when a cross-month refund exceeds current-month spending.
        if expCents < 0 {
            incCents += (-expCents)
            expCents = 0
        }
        return (
            MoneyMath.fromCents(incCents),
            MoneyMath.fromCents(expCents),
            MoneyMath.fromCents(trfCents),
            rows
        )
    }

    public static func periodSummary(year: Int, month: Int, in doc: LedgerDocument) -> PeriodSummary {
        let cur = periodTotals(year: year, month: month, in: doc)
        let balance = MoneyMath.round2(cur.income - cur.expense)
        let rate: Double? = cur.income > 0 ? (balance / cur.income) * 100.0 : nil

        // Cross-year MoM (Jan compares to Dec of previous year) or YoY (full year compares to previous year).
        let prevCoords: (Int, Int) = month == 0
            ? (year - 1, 0)
            : (month == 1 ? (year - 1, 12) : (year, month - 1))

        let prev = periodTotals(year: prevCoords.0, month: prevCoords.1, in: doc)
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

    public static func monthlySeries(year: Int, in doc: LedgerDocument) -> [MonthlyPoint] {
        (1...12).map { m in
            let bundle = periodTotals(year: year, month: m, in: doc)
            return MonthlyPoint(year: year, month: m, income: bundle.income, expense: bundle.expense)
        }
    }

    /// Computes exact period statistics for a single account using integer cents, including transfers.
    public static func accountPeriodStats(for accountId: String, year: Int, month: Int, in doc: LedgerDocument) -> AccountPeriodStats {
        var inc: Int64 = 0
        var exp: Int64 = 0
        var trfIn: Int64 = 0
        var trfOut: Int64 = 0
        for tx in doc.transactions where tx.include && inPeriod(iso: tx.date, year: year, month: month) {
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
    public static func netWorthSeries(endingYear: Int, endingMonth: Int, months count: Int = 12, in doc: LedgerDocument) -> [NetWorthPoint] {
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

        for tx in doc.transactions where tx.include {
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
        let bal = accountBalance(for: account.id, in: doc)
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
    public static func pendingReimbursements(in doc: LedgerDocument) -> (count: Int, total: Double, items: [Transaction]) {
        let list = sortNewestFirst(doc.transactions.filter(\.isReimbursePending))
        let cents = list.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
        return (list.count, MoneyMath.fromCents(cents), list)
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

    public static func budgetOverview(year: Int, month: Int, in doc: LedgerDocument, now: Date = Date()) -> BudgetOverview {
        let cur = periodTotals(year: year, month: month, in: doc)
        var spentByCat: [String: Int64] = [:]
        for tx in cur.rows {
            if tx.type == .expense {
                spentByCat[tx.category, default: 0] += MoneyMath.toCents(tx.amount)
            } else if tx.isExpenseOffset, let offsetCat = tx.offsetExpenseCategory {
                spentByCat[offsetCat, default: 0] -= MoneyMath.toCents(tx.amount)
            }
        }

        let factor = month == 0 ? 12.0 : 1.0
        var seen: Set<String> = []
        var items: [CategoryBudgetItem] = []

        for cat in doc.expenseCategories {
            seen.insert(cat.name)
            let netCents = max(Int64(0), spentByCat[cat.name] ?? 0)
            let spent = MoneyMath.fromCents(netCents)
            let budget = MoneyMath.round2(cat.budget * factor)
            if spent > 0 || budget > 0 {
                items.append(CategoryBudgetItem(name: cat.name, spent: spent, budget: budget))
            }
        }
        // Include expenses whose category was removed from settings.
        for (name, cents) in spentByCat where !seen.contains(name) && cents > 0 {
            items.append(CategoryBudgetItem(name: name, spent: MoneyMath.fromCents(cents), budget: 0))
        }

        items.sort { lhs, rhs in
            if lhs.ratio != rhs.ratio { return lhs.ratio > rhs.ratio }
            return lhs.spent > rhs.spent
        }

        let categoryBudgetSumCents = items.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.budget) }
        let categoryBudgetSum = MoneyMath.fromCents(categoryBudgetSumCents)
        let usesCustomTotalBudget: Bool
        let totalBudget: Double
        if let customMonthly = doc.settings.monthlyTotalBudget, customMonthly > 0 {
            totalBudget = MoneyMath.round2(customMonthly * factor)
            usesCustomTotalBudget = true
        } else {
            totalBudget = categoryBudgetSum
            usesCustomTotalBudget = false
        }

        let totalSpent = cur.expense
        let remaining = MoneyMath.round2(totalBudget - totalSpent)
        let ratio = totalBudget > 0 ? totalSpent / totalBudget : 0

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

    public static func filteredLedger(doc: LedgerDocument, filter: LedgerFilter) -> FilteredLedgerResult {
        let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let accountNames = Dictionary(uniqueKeysWithValues: doc.accounts.map { ($0.id, $0.name.lowercased()) })

        let matched = doc.transactions.filter { tx in
            if !filter.ignorePeriod {
                guard inPeriod(iso: tx.date, year: filter.year, month: filter.month) else { return false }
            }
            switch filter.type {
            case .all: break
            case .expense: guard tx.type == .expense else { return false }
            case .income: guard tx.type == .income else { return false }
            case .transfer: guard tx.type == .transfer else { return false }
            case .reimbursePending: guard tx.isReimbursePending else { return false }
            case .refund: guard tx.isExpenseOffset || tx.isReimbursed else { return false }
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
                dayExpense: MoneyMath.fromCents(max(0, dayExp))
            ))
        }

        for tx in sorted {
            let amt = MoneyMath.toCents(tx.amount)
            let counted = tx.include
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

        if expCents < 0 {
            incCents += (-expCents)
            expCents = 0
        }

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
            .filter { inPeriod(iso: $0.date, year: year, month: month) }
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
        let ym = String(format: "%04d-%02d", cal.component(.year, from: now), cal.component(.month, from: now))
        let day = cal.component(.day, from: now)
        return doc.recurringRules
            .filter { $0.enabled && $0.dayOfMonth <= day && $0.lastHandledMonth != ym }
            .sorted { $0.dayOfMonth < $1.dayOfMonth }
    }

    public static func goalProgress(for goal: SavingsGoal, in doc: LedgerDocument) -> (current: Double, ratio: Double, remaining: Double) {
        let current: Double
        if let accountId = goal.accountId, !accountId.isEmpty {
            current = accountBalance(for: accountId, in: doc)
        } else {
            current = netWorth(in: doc)
        }
        let ratio = goal.target > 0 ? max(0, current / goal.target) : 0
        let remaining = MoneyMath.round2(max(0, goal.target - current))
        return (current, ratio, remaining)
    }
}
