import Foundation

/// Per document, bounded to two overview periods and one detail filter.
/// A cache hit still reads the observable document so SwiftUI stays subscribed.
@MainActor final class LedgerCache {
    var summary: (day: String, years: [Int], netWorth: Double)?

    struct Period: Equatable {
        let day: String
        let year: Int
        let month: Int
    }

    struct HomeKey: Equatable {
        let period: Period
        let visible: Set<HomeModuleID>
        let hidden: Bool
        let revision: Int
    }

    var home: [(HomeKey, OverviewData)] = []
    var tree: (Period, IncomeTree)?
    var trend: (String, Int, [MonthlyPoint])?
    var filtered: (String, LedgerFilter, FilteredLedgerResult)?
    var settlement: (day: String, credits: SettlementIndex, pending: (count: Int, total: Double, items: [Transaction]))?
    var settledByExpense: [String: Int64]?

    // Reuse the parsed date of a busy day. Keep comparison periods for deltas and rollover.
    func overviewLedger(_ source: LedgerDocument, year: Int, month: Int) -> LedgerDocument {
        guard month > 0 else { return source }
        let key = year * 12 + month
        var days: [String: Bool] = [:]
        var scoped = source
        scoped.transactions = source.transactions.filter { tx in
            if let match = days[tx.date] { return match }
            guard let date = LedgerDate.components(of: tx.date) else { return false }
            let index = date.year * 12 + date.month
            let match = index == key || index == key - 1
            days[tx.date] = match
            return match
        }
        return scoped
    }

    func monthlySeries(_ source: LedgerDocument, year: Int, today: String) -> [MonthlyPoint] {
        if let trend, trend.0 == today, trend.1 == year { return trend.2 }
        let series = LedgerCalculator.monthlySeries(year: year, in: source, asOf: today)
        trend = (today, year, series)
        return series
    }

    /// Single-pass O(N) reimbursement/refund index matching `LedgerDocument.settledCents(_:)` identically.
    func settledCents(for txId: String, in source: LedgerDocument) -> Int64 {
        if let map = settledByExpense {
            return map[txId] ?? 0
        }
        var map: [String: Int64] = [:]
        for tx in source.transactions where tx.include && tx.balanceOnly != true && tx.isPendingPlanned != true && tx.isExpenseOffset {
            if let refId = tx.refundForTxId {
                map[refId, default: 0] += MoneyMath.toCents(tx.amount)
            }
        }
        settledByExpense = map
        return map[txId] ?? 0
    }
}

extension AppState {
    private var periodKey: LedgerCache.Period {
        .init(day: today, year: selectedYear, month: selectedMonth)
    }

    var cachedSummary: (day: String, years: [Int], netWorth: Double) {
        let doc = document
        if let saved = ledgerCache.summary, saved.day == today { return saved }
        let value = (today, LedgerCalculator.availableYears(in: doc), LedgerCalculator.netWorth(in: doc, asOf: today))
        ledgerCache.summary = value
        return value
    }

    func overview(_ visible: [HomeModuleID]) -> OverviewData {
        _ = document
        let key = LedgerCache.HomeKey(period: periodKey, visible: Set(visible), hidden: hideAmounts, revision: planResultRevision)
        if let saved = ledgerCache.home.first(where: { $0.0 == key }) { return saved.1 }
        let value = OverviewData(state: self, visible: visible)
        if ledgerCache.home.count >= 2 { ledgerCache.home.removeFirst() }
        ledgerCache.home.append((key, value))
        return value
    }

    var incomeTree: IncomeTree {
        let doc = document
        let key = periodKey
        if let saved = ledgerCache.tree, saved.0 == key { return saved.1 }
        let value = IncomeTree(doc: doc, year: key.year, month: key.month, today: key.day)
        ledgerCache.tree = (key, value)
        return value
    }

    var cachedLedger: FilteredLedgerResult {
        let doc = document
        let filter = ledgerFilter
        if let saved = ledgerCache.filtered, saved.0 == today, saved.1 == filter { return saved.2 }
        let value = LedgerCalculator.filteredLedger(doc: doc, filter: filter, asOf: today)
        ledgerCache.filtered = (today, filter, value)
        return value
    }

    var cachedSettlement: (day: String, credits: SettlementIndex, pending: (count: Int, total: Double, items: [Transaction])) {
        let doc = document
        if let saved = ledgerCache.settlement, saved.day == today { return saved }
        let value = (
            today,
            SettlementIndex(ledger: doc, asOf: today),
            LedgerCalculator.pendingReimbursements(in: doc, asOf: today)
        )
        ledgerCache.settlement = value
        return value
    }

    func settledCents(for txId: String) -> Int64 {
        let doc = document
        return ledgerCache.settledCents(for: txId, in: doc)
    }
}
