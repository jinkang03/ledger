import Foundation

enum PaydayFrequency: String, Codable, CaseIterable, Sendable {
    case once, twice, irregular
    var label: String {
        switch self {
        case .once: "每月一次"
        case .twice: "每月多次"
        case .irregular: "不固定"
        }
    }
}

struct CardRisk: Identifiable, Decodable, Sendable {
    let id: String
    let need, balance, shortfall: Int64
}

extension Transaction {
    func canDistribute(on today: String) -> Bool {
        type == .income && include && !isPing && !isExpenseOffset &&
            balanceOnly != true && isPendingPlanned != true && date <= today && amount > 0
    }
}

extension LedgerDocument {
    var everydayIDs: Set<String> {
        let custom = plan.useCustomAccounts || !plan.accounts.isEmpty
        return Set(activeAccounts.filter { custom ? plan.accounts.contains($0.id) : ($0.effectiveKind != .credit && $0.savingsOnly != true) }.map(\.id))
    }

    func pocketCapacity(account: String, excluding: String? = nil, today: String) -> Int64 {
        let balance = MoneyMath.toCents(LedgerCalculator.accountBalance(for: account, in: self, asOf: today))
        let committed = plan.pockets.filter { $0.accountID == account && $0.id != excluding }
            .reduce(Int64(0)) { $0 + $1.balanceCents(asOf: today) }
        return balance - committed
    }

    // 3.1 encoded the income reference inside the generated ID. Match the longest
    // real transaction ID so that overlapping prefixes never claim the same row.
    func incomeReference(for row: Allocation) -> String? {
        if let id = row.incomeID, !id.isEmpty { return id }
        guard row.id.hasPrefix("dist-") else { return nil }
        return transactions.lazy.filter { $0.type == .income && row.id.hasPrefix("dist-" + $0.id + "-") }
            .map(\.id).max { $0.count < $1.count }
    }

    func splits(for id: String) -> [Allocation] {
        allocations.filter { incomeReference(for: $0) == id }
    }

    func previousSplit(for income: Transaction, today: String) -> [Distribution] {
        let byIncome = Dictionary(grouping: allocations.filter { $0.draft != true }) { incomeReference(for: $0) ?? "" }
        for tx in LedgerCalculator.sortNewestFirst(transactions.filter {
            $0.id != income.id && $0.category == income.category && $0.canDistribute(on: today) && $0.date <= income.date
        }) {
            guard let rows = byIncome[tx.id], rows.reduce(Int64(0), { $0 + MoneyMath.toCents($1.amount) }) == MoneyMath.toCents(tx.amount) else { continue }
            return rows.map { row in
                Distribution(name: row.note, to: row.toAccountId == tx.accountId ? income.accountId : row.toAccountId,
                             percent: row.share != nil, value: row.share ?? MoneyMath.toCents(row.amount),
                             takesRemaining: row.takesRemaining)
            }
        }
        return []
    }

    func splitStatus(_ tx: Transaction) -> String { allocationState(tx).rawValue }

    enum AllocationState: String {
        case empty = "未分配", review = "分配待核对", draft = "草稿待确认", unfinished = "部分分配 · 草稿"
        case complete = "已全部分配", partial = "部分分配"
    }

    func allocationState(_ tx: Transaction) -> AllocationState {
        let rows = splits(for: tx.id)
        guard !rows.isEmpty else { return .empty }
        let total = rows.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
        if total > MoneyMath.toCents(tx.amount) || rows.contains(where: { $0.fromAccountId != tx.accountId }) { return .review }
        if rows.contains(where: { $0.draft == true }) { return total == MoneyMath.toCents(tx.amount) ? .draft : .unfinished }
        return total == MoneyMath.toCents(tx.amount) ? .complete : .partial
    }

    var savedSchemes: [(name: String, rules: [Distribution])] {
        let grouped = Dictionary(grouping: plan.distributions) { $0.scheme ?? "原有分配规则" }
        return grouped.keys.sorted().map { key in
            (key, (grouped[key] ?? []).sorted { ($0.order ?? 0) < ($1.order ?? 0) })
        }
    }

    /// Validate the entire sheet against the latest document before replacing any rows.
    mutating func replaceSplit(income: Transaction, previous: [Allocation], rows: [Allocation],
                               draft: Bool, today: String, remove: Bool = false) -> String? {
        guard income.canDistribute(on: today), transactions.contains(income),
              splits(for: income.id) == previous else { return "收入或分配有变化，请重新打开核对。" }
        let oldIDs = Set(previous.map(\.id))
        let usedIDs = Set(allocations.map(\.id)).subtracting(oldIDs)
        let accounts = Set(activeAccounts.map(\.id))
        guard rows.count == Set(rows.map(\.id)).count, rows.allSatisfy({
            !usedIDs.contains($0.id) && $0.fromAccountId == income.accountId &&
            accounts.contains($0.toAccountId) && $0.amount > 0 && MoneyMath.toCents($0.amount) > 0
        }) else { return "请核对去向账户和金额，已归档的账户需先恢复。" }
        let total = rows.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
        let limit = MoneyMath.toCents(income.amount)
        guard remove ? rows.isEmpty : (!rows.isEmpty && total <= limit && (draft || total == limit)) else {
            return "请分完这笔收入，或将未完成的分配存为草稿。"
        }
        let linked = Set(transactions.compactMap(\.sourceAllocation))
        for old in previous where linked.contains(old.id) {
            guard !draft, rows.contains(where: { $0.id == old.id && $0.toAccountId == old.toAccountId && $0.amount == old.amount }) else {
                return "已实记的项目请先在「计划与实记」解除关联，转账流水会保留。"
            }
        }
        let now = Date().timeIntervalSince1970
        allocations.removeAll { oldIDs.contains($0.id) }
        for id in oldIDs.subtracting(rows.map(\.id)) { deletedIds[id] = now }
        for var row in rows {
            row.incomeID = income.id
            row.draft = draft
            row.source = income.category
            row.date = income.date
            plan.revisions[row.id] = now
            deletedIds.removeValue(forKey: row.id)
            allocations.append(row)
        }
        return nil
    }

    mutating func saveScheme(name: String, category: String, rules: [Distribution]) {
        let now = Date().timeIntervalSince1970
        for old in plan.distributions where (old.scheme ?? "原有分配规则") == name {
            deletedIds[old.id] = now
        }
        plan.distributions.removeAll { ($0.scheme ?? "原有分配规则") == name }
        for (index, var rule) in rules.enumerated() {
            rule.id = UUID().uuidString
            rule.scheme = name
            rule.category = category
            rule.order = index
            plan.distributions.append(rule)
            plan.revisions["dist:" + rule.id] = now
        }
    }
}

enum SplitKind: String, CaseIterable { case fixed = "金额", percent = "比例", rest = "全部余款" }

struct SplitLine: Identifiable {
    var id = "al-" + UUID().uuidString.lowercased()
    var account: String
    var note = ""
    var input = ""
    var kind: SplitKind = .fixed

    init(account: String) { self.account = account }
    init(row: Allocation) {
        self.id = row.id
        self.account = row.toAccountId
        self.note = row.note
        self.kind = row.takesRemaining == true ? .rest : (row.share == nil ? .fixed : .percent)
        self.input = showInput(row.share ?? MoneyMath.toCents(row.amount))
    }
    init(rule: Distribution) {
        self.account = rule.to
        self.note = rule.name
        self.kind = rule.takesRemaining == true ? .rest : (rule.percent ? .percent : .fixed)
        self.input = showInput(rule.value)
    }

    var rule: Distribution? {
        let value = kind == .rest ? 0 : strictNonNegativeCents(input)
        guard !account.isEmpty, let value, kind == .rest || value > 0, kind != .percent || value <= 10000 else { return nil }
        return Distribution(name: note, to: account, percent: kind == .percent, value: value, takesRemaining: kind == .rest)
    }
}

struct SplitPreview {
    let total: Int64
    let amounts: [Int64]
    let remainder: Int64
    let valid: Bool

    init(lines: [SplitLine], income: Int64) {
        // Display over-allocation rather than silently truncating a user's amount.
        var requested: [Int64] = []
        var restIndex: Int?
        var correct = !lines.isEmpty
        var left = income
        for (i, line) in lines.enumerated() {
            guard let rule = line.rule else { correct = false; requested.append(0); continue }
            if rule.takesRemaining == true {
                if restIndex != nil { correct = false }
                restIndex = i
                requested.append(0)
            } else {
                let amount = rule.percent ? (income * rule.value + 5000) / 10000 : rule.value
                if amount == 0 { correct = false }
                requested.append(amount)
                left -= amount
            }
        }
        if let i = restIndex, left > 0 { requested[i] = left; left = 0 }
        self.amounts = requested
        self.remainder = left
        self.total = income - left
        self.valid = correct && left >= 0
    }
}

// Keep planned amounts separate from what has actually moved between accounts.
struct AllocationDashboard: Equatable, Sendable {
    struct Branch: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let tint: String
        var retained: Int64 = 0
        var booked: Int64 = 0
        var outstanding: Int64 = 0
        var review: Int64 = 0
        var total: Int64 { retained + booked + outstanding + review }
        var sources: Set<String> = []
        var permille = 0

        mutating func add(_ row: Allocation, status: AllocationLinkStatus) {
            let cents = MoneyMath.toCents(row.amount)
            switch status {
            case .selfRetained: retained += cents
            case .matched: booked += cents
            case .unlinked: outstanding += cents
            case .partial(_, let settled, let left):
                booked += settled
                outstanding += left
            case .mismatched: review += cents
            }
            sources.insert(row.source.isEmpty ? "其他" : row.source)
        }
    }
    let branches: [Branch]
    let count: Int
    let total: Int64
    let open: Int
    let drafts: Int
    let unbound: Int

    init(doc: LedgerDocument, year: Int, month: Int, today: String) {
        let eligible = doc.transactions.filter {
            $0.canDistribute(on: today) && LedgerCalculator.inPeriod(iso: $0.date, year: year, month: month)
        }
        let byID = Dictionary(uniqueKeysWithValues: eligible.map { ($0.id, $0) })
        let linked = Dictionary(grouping: doc.transactions.filter { $0.sourceAllocation != nil }) { $0.sourceAllocation ?? "" }
        let accounts = Dictionary(uniqueKeysWithValues: doc.accounts.map { ($0.id, $0) })
        var totals: [String: Int64] = [:]
        var draftIDs = Set<String>(), invalid = Set<String>()
        var destinations: [String: Branch] = [:]
        var rows = 0, manual = 0
        for row in doc.allocations where LedgerCalculator.inPeriod(iso: row.date, year: year, month: month) {
            let incomeID = doc.incomeReference(for: row)
            if row.draft == true {
                if let incomeID, byID[incomeID] != nil { draftIDs.insert(incomeID) }
                continue
            }
            let cents = MoneyMath.toCents(row.amount)
            guard cents > 0 else { continue }
            if let id = incomeID {
                totals[id, default: 0] += cents
                if byID[id]?.accountId != row.fromAccountId { invalid.insert(id) }
            } else { manual += 1 }
            let key = row.toAccountId
            let account = accounts[key]
            var branch = destinations[key] ?? Branch(id: key, name: account?.name ?? "原账户", tint: account?.tint ?? "#808896")
            let status = doc.allocationLinkStatus(for: row, linked: linked[row.id] ?? [], asOf: today)
            branch.add(row, status: status)
            destinations[key] = branch
            rows += 1
        }
        var sorted = destinations.values.sorted {
            if $0.total != $1.total { return $0.total > $1.total }
            return $0.name == $1.name ? $0.id < $1.id : $0.name < $1.name
        }
        let sum = sorted.reduce(Int64(0)) { $0 + $1.total }
        // Largest remainder rounding keeps the visible percentages at exactly 100%.
        if sum > 0 {
            let scaled = sorted.map { Double($0.total) / Double(sum) * 1000 }
            var units = scaled.map { Int($0) }
            let order = sorted.indices.sorted {
                let a = scaled[$0] - Double(units[$0]), b = scaled[$1] - Double(units[$1])
                return a == b ? $0 < $1 : a > b
            }
            for i in order.prefix(max(0, 1000 - units.reduce(0, +))) { units[i] += 1 }
            for i in sorted.indices { sorted[i].permille = units[i] }
        }
        self.branches = sorted
        self.count = rows
        self.total = sum
        self.drafts = draftIDs.count
        self.unbound = manual
        self.open = eligible.filter {
            draftIDs.contains($0.id) || invalid.contains($0.id) || totals[$0.id] != MoneyMath.toCents($0.amount)
        }.count
    }
}

