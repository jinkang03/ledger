import Foundation

/// Per document, bounded to two overview periods and one detail filter.
/// A cache hit still reads the observable document so SwiftUI stays subscribed.
@MainActor final class DesktopCache {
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
    var filtered: (String, LedgerFilter, FilteredLedgerResult)?
    var settlement: (day: String, credits: SettlementIndex, pending: (count: Int, total: Double, items: [Transaction]))?
}

extension AppState {
    private var periodKey: DesktopCache.Period { .init(day: today, year: selectedYear, month: selectedMonth) }
    var desktopSummary: (day: String, years: [Int], netWorth: Double) {
        let doc = document
        if let saved = desktopCache.summary, saved.day == today { return saved }
        let value = (today, LedgerCalculator.availableYears(in: doc), LedgerCalculator.netWorth(in: doc, asOf: today))
        desktopCache.summary = value
        return value
    }
    func overview(_ visible: [HomeModuleID]) -> OverviewData {
        _ = document
        let key = DesktopCache.HomeKey(period: periodKey, visible: Set(visible), hidden: hideAmounts, revision: planResultRevision)
        if let saved = desktopCache.home.first(where: { $0.0 == key }) { return saved.1 }
        let value = OverviewData(state: self, visible: visible)
        if desktopCache.home.count >= 2 { desktopCache.home.removeFirst() }
        desktopCache.home.append((key, value))
        return value
    }
    var incomeTree: IncomeTree {
        let doc = document, key = periodKey
        if let saved = desktopCache.tree, saved.0 == key { return saved.1 }
        let value = IncomeTree(doc: doc, year: key.year, month: key.month, today: key.day)
        desktopCache.tree = (key, value)
        return value
    }
    var desktopLedger: FilteredLedgerResult {
        let doc = document, filter = ledgerFilter
        if let saved = desktopCache.filtered, saved.0 == today, saved.1 == filter { return saved.2 }
        let value = LedgerCalculator.filteredLedger(doc: doc, filter: filter, asOf: today)
        desktopCache.filtered = (today, filter, value)
        return value
    }
    var desktopSettlement: (day: String, credits: SettlementIndex, pending: (count: Int, total: Double, items: [Transaction])) {
        let doc = document
        if let saved = desktopCache.settlement, saved.day == today { return saved }
        let value = (today, SettlementIndex(ledger: doc, asOf: today),
                     LedgerCalculator.pendingReimbursements(in: doc, asOf: today))
        desktopCache.settlement = value
        return value
    }
}
