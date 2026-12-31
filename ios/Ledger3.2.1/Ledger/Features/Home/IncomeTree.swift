import SwiftUI

/// An income is the root of its own plan, even if the plan was edited in a different month.
/// Independent historical plans do not create income.
struct IncomeTree: Sendable {
    struct Leaf: Identifiable, Sendable {
        let id: String
        let destinationID: String?
        let name: String
        let note: String
        let cents: Int64
        let status: String
        let attention: Bool
    }
    struct Source: Identifiable, Sendable {
        let tx: Transaction
        var id: String { tx.id }
        let account: String
        let leaves: [Leaf]
        let discrepancy: Int64
        let draft: Bool
        let wrongAccount: Bool
        let invalidDestination: Bool
    }
    let title: String
    let total: Int64
    let sources: [Source]
    let independent: [Allocation]
    let distribution: Distribution

    /// Entries point into this same immutable tree. No copied transactions or page-specific subtotals.
    struct Contribution: Identifiable, Sendable {
        let id: String
        let source: Int
        let leaf: Int
        let cents: Int64
    }
    struct Destination: Identifiable, Sendable {
        var id: String { branch.id }
        var branch: AllocationDashboard.Branch
        var entries: [Contribution] = []
        var sourceCount = 0
        mutating func record(_ row: Allocation, status: AllocationLinkStatus, source: Int, leaf: Int) {
            branch.add(row, status: status)
            if entries.last?.source != source { sourceCount += 1 }
            entries.append(.init(id: row.id, source: source, leaf: leaf, cents: MoneyMath.toCents(row.amount)))
        }
    }
    struct Distribution: Sendable {
        var destinations: [Destination] = []
        var allocated: Int64 = 0
        var draft: Int64 = 0
        var unassigned: Int64 = 0
        var review: Int64 = 0
    }

    init(doc: LedgerDocument, year: Int, month: Int, today: String) {
        title = "\(year) 年" + (month == 0 ? "全年" : " \(month) 月")
        let incomes = LedgerCalculator.sortNewestFirst(doc.transactions.filter {
            $0.canDistribute(on: today) && LedgerCalculator.inPeriod(iso: $0.date, year: year, month: month)
        })
        total = incomes.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
        let ids = Set(incomes.map(\.id))
        var byIncome: [String: [Allocation]] = [:]
        var legacy: [Allocation] = []
        for row in doc.allocations {
            if let id = doc.incomeReference(for: row) {
                if ids.contains(id) { byIncome[id, default: []].append(row) }
            } else if row.draft != true && LedgerCalculator.inPeriod(iso: row.date, year: year, month: month) {
                legacy.append(row)
            }
        }
        independent = legacy
        var transfers: [String: [Transaction]] = [:]
        if !byIncome.isEmpty {
            for tx in doc.transactions {
                if let id = tx.sourceAllocation { transfers[id, default: []].append(tx) }
            }
        }
        let accounts = Dictionary(doc.accounts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let duplicates = Dictionary(grouping: doc.accounts, by: \.name)
        var names: [String: String] = [:]
        for account in doc.accounts {
            let peers = duplicates[account.name] ?? []
            let suffix: String
            if peers.count > 1 {
                let tail = account.tail
                if !tail.isEmpty && peers.filter({ $0.tail == tail }).count == 1 {
                    suffix = " · " + tail
                } else {
                    suffix = " · \(1 + (peers.firstIndex(where: { $0.id == account.id }) ?? 0))"
                }
            } else { suffix = "" }
            names[account.id] = account.name + suffix
        }
        var summary = Distribution()
        var grouped: [String: Destination] = [:]
        sources = incomes.enumerated().map { sourceIndex, tx in
            let rows = byIncome[tx.id] ?? []
            let cents = MoneyMath.toCents(tx.amount)
            let remaining = rows.reduce(cents) { $0 - MoneyMath.toCents($1.amount) }
            let draft = rows.contains { $0.draft == true }
            let wrongAccount = rows.contains { $0.fromAccountId != tx.accountId }
            let invalid = rows.contains { accounts[$0.toAccountId] == nil || MoneyMath.toCents($0.amount) <= 0 }
            // Quarantine a broken plan as a whole. It must not inflate another account or
            // silently offset the unallocated balance of an unrelated income.
            let review = remaining < 0 || wrongAccount || invalid
            if review { summary.review += cents }
            else { summary.unassigned += remaining }
            var leaves: [Leaf] = rows.enumerated().map { leafIndex, row in
                let label: String
                let attention: Bool
                if row.draft == true {
                    label = "草稿"
                    attention = true
                    if !review { summary.draft += MoneyMath.toCents(row.amount) }
                } else {
                    let status = doc.allocationLinkStatus(for: row, linked: transfers[row.id] ?? [], asOf: today)
                    if !review, let account = accounts[row.toAccountId] {
                        let key = account.id
                        grouped[key, default: Destination(branch: .init(id: key, name: names[key] ?? account.name, tint: account.tint))]
                            .record(row, status: status, source: sourceIndex, leaf: leafIndex)
                    }
                    switch status {
                    case .selfRetained: label = "原卡留存"; attention = false
                    case .matched: label = "已转账"; attention = false
                    case .unlinked: label = "待转账"; attention = true
                    case .partial(_, _, let left):
                        label = "还需转 " + MoneyMath.format(MoneyMath.fromCents(left))
                        attention = true
                    case .mismatched: label = "转账待核对"; attention = true
                    }
                }
                return Leaf(id: "row-" + row.id, destinationID: review || row.draft == true ? nil : row.toAccountId,
                            name: names[row.toAccountId] ?? "未知账户",
                            note: row.note.isEmpty || row.note == label ? tx.category : row.note,
                            cents: MoneyMath.toCents(row.amount), status: label, attention: attention)
            }
            if remaining > 0 {
                leaves.append(Leaf(id: "remaining", destinationID: nil, name: "待分配", note: "", cents: remaining,
                                   status: "选择去向账户", attention: true))
            }
            return Source(tx: tx, account: names[tx.accountId] ?? "未知账户", leaves: leaves,
                          discrepancy: max(0, -remaining), draft: draft,
                          wrongAccount: wrongAccount, invalidDestination: invalid)
        }
        summary.destinations = grouped.values.sorted { lhs, rhs in
            if lhs.branch.total != rhs.branch.total { return lhs.branch.total > rhs.branch.total }
            if lhs.branch.name != rhs.branch.name { return lhs.branch.name < rhs.branch.name }
            return lhs.id < rhs.id
        }
        summary.allocated = summary.destinations.reduce(Int64(0)) { $0 + $1.branch.total }
        distribution = summary
    }
}

/// Shared pitch keeps the outgoing nodes aligned with the account cards.
/// The last, partially filled page is centered, without stretching its nodes.
struct MobileFlowLayout: Equatable {
    static let gap: CGFloat = 7
    let columns: Int
    let cardWidth: CGFloat
    init(width: CGFloat, minimum: CGFloat) {
        let gap = Self.gap
        columns = max(1, min(6, Int((max(0, width) + gap) / (max(1, minimum) + gap))))
        cardWidth = max(0, min(max(178, minimum), (width + gap) / CGFloat(columns) - gap))
    }
    func center(_ index: Int, of count: Int, in width: CGFloat) -> CGFloat {
        width / 2 + (CGFloat(index) - CGFloat(count - 1) / 2) * (cardWidth + Self.gap)
    }
    // Order just the visible band. Entry indexes always refer to the unchanged model.
    func ordered(_ leaves: [IncomeTree.Leaf], accounts: [IncomeTree.Destination]) -> [IncomeTree.Leaf] {
        guard leaves.count <= columns, accounts.count <= columns,
              leaves.allSatisfy({ $0.destinationID != nil }) else { return leaves }
        let order = Dictionary(uniqueKeysWithValues: accounts.enumerated().map { ($1.id, $0) })
        return leaves.sorted { (order[$0.destinationID ?? ""] ?? columns) < (order[$1.destinationID ?? ""] ?? columns) }
    }

    func pages(_ count: Int) -> [Range<Int>] {
        stride(from: 0, to: count, by: columns).map { $0..<min(count, $0 + columns) }
    }
}

struct IncomeTreeCard: View {
    @Environment(AppState.self) private var state
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .caption) private var minimum: CGFloat = 96
    let tree: IncomeTree
    var compact = false

    @State private var width: CGFloat = 320
    @State private var offset = 0
    @State private var page: Int? = 0
    @State private var selected: String?
    private var layout: MobileFlowLayout { MobileFlowLayout(width: width, minimum: minimum) }
    private var accent: Color { state.accentColor(for: colorScheme) }
    private var totals: IncomeTree.Distribution { tree.distribution }
    private var accounts: [IncomeTree.Destination] { totals.destinations }
    private var sourceIndex: Int { min(max(0, offset), max(0, tree.sources.count - 1)) }
    private var stacked: Bool { typeSize >= .xxLarge || width < 296 }
    private var row: AnyLayout {
        stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 6))
    }
    private func money(_ cents: Int64) -> String { state.money(MoneyMath.fromCents(cents)) }
    private func tone(_ n: Int) -> Color {
        let palette: [Color] = [.cyan, .indigo, .orange, .teal, .pink, .purple]
        return palette[n % palette.count]
    }
    private func reset() {
        offset = 0
        page = 0
        selected = nil
    }
    private func change(_ action: () -> Void) {
        Haptics.selection()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18), action)
    }

    var body: some View {
        LedgerCard(padding: 12) {
            VStack(spacing: 0) {
                if state.hideAmounts {
                    LabeledContent("资金流向", value: "已隐藏")
                        .accessibilityLabel("资金流向，金额已隐藏")
                } else {
                    header
                    if tree.sources.isEmpty {
                        Text("本期还没有可分配的到账收入")
                            .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
                    } else {
                        totalNode
                        sourceSection(tree.sources[sourceIndex])
                        summary
                    }
                    independentPlans
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onChange(of: tree.title) { reset() }
            .onChange(of: state.bookID) { reset() }
            .onChange(of: state.hideAmounts) { reset() }
            .onChange(of: layout.columns) { page = 0 }
            .onChange(of: tree.sources.count) { offset = sourceIndex; page = 0 }
            .onChange(of: accounts.map(\.id)) { _, ids in
                if let selected, !ids.contains(selected) { self.selected = nil }
            }
            #if DEBUG
            .onAppear {
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--qa-next-income") { offset = 1 }
                if args.contains("--qa-expand-account") { selected = "life" }
            }
            #endif
        }
    }

    private var header: some View {
        row {
            Label("资金流向", systemImage: "arrow.triangle.branch").font(.headline)
            Text(tree.title).font(.caption).foregroundStyle(.secondary)
            if !stacked { Spacer(minLength: 0) }
            if compact {
                NavigationLink { IncomeDistribution() } label: {
                    CardHeaderActionLabel("分配与核对", color: accent)
                }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, compact ? 4 : 14)
    }

    private var totalNode: some View {
        VStack(spacing: 2) {
            Text("到账收入合计 · \(tree.sources.count) 笔").font(.caption.weight(.semibold))
            Text(money(tree.total)).font(.title3.bold()).monospacedDigit().minimumScaleFactor(0.65).lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 9)
        .background(LinearGradient(colors: [Color(hex: "#1E64C7"), Color(hex: "#5141BD")],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func node(_ color: Color, active: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return shape.fill(reduceTransparency ? Color(uiColor: .secondarySystemGroupedBackground) :
                            color.opacity(active ? 0.21 : (colorScheme == .dark ? 0.16 : 0.09)))
            .overlay(shape.strokeBorder(color.opacity(active ? 0.95 : 0.44), lineWidth: active ? 1.7 : 0.85))
    }

    private func pager(_ step: Int, index: Int, count: Int, unit: String,
                       go: @escaping (Int) -> Void) -> some View {
        let target = index + step
        let valid = (0..<count).contains(target)
        return Button {
            if valid { change { go(target) } }
        } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 13, weight: .bold)).foregroundStyle(accent)
                .frame(width: 31, height: 31).background(accent.opacity(0.1), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!valid).opacity(valid ? 1 : 0.35)
        .accessibilityLabel((step < 0 ? "上一" : "下一") + unit)
    }

    private func goToSource(_ index: Int) {
        // Replace the group as a unit. Cross-fading old and new amounts can
        // leave both visible at once when switching between three and five cards.
        withAnimation(nil) {
            offset = index
            page = 0
        }
    }

    private func sourceHeader(_ source: IncomeTree.Source, color: Color) -> some View {
        let tx = source.tx
        return NavigationLink { IncomePlanner(income: tx) } label: {
            VStack(alignment: .leading, spacing: 4) {
                row {
                    HStack(spacing: 4) {
                        Circle().fill(color).frame(width: 8, height: 8)
                        Text(tx.category).font(.subheadline.bold()).lineLimit(2)
                        if tree.sources.count > 1 {
                            Text("\(sourceIndex + 1)/\(tree.sources.count)")
                                .font(.caption2).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                        }
                    }
                    if !stacked { Spacer(minLength: 0) }
                    HStack(spacing: 3) {
                        Text(state.money(tx.amount)).font(.subheadline.bold()).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.65)
                        Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.secondary)
                    }.layoutPriority(1)
                }
                Text([String(tx.date.suffix(5)), source.account, tx.note].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                if source.discrepancy > 0 || source.invalidDestination || source.wrongAccount {
                    Text(source.discrepancy > 0 ? "超额 " + money(source.discrepancy) + "，请核对" : "账户或金额异常，请核对")
                        .font(.caption).foregroundStyle(AppTheme.expenseColor)
                } else if source.draft {
                    Text("含草稿，点击继续分配").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(node(color)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("查看或修改这笔收入的分配")
    }

    private func sourceSection(_ source: IncomeTree.Source) -> some View {
        let color = tone(sourceIndex)
        let count = tree.sources.count
        let pages = layout.pages(source.leaves.count)
        let current = min(max(page ?? 0, 0), max(0, pages.count - 1))
        return VStack(spacing: 0) {
            Rectangle().fill(color.opacity(0.75)).frame(width: 1.5, height: 13)
            HStack(spacing: 1) {
                if count > 1 { pager(-1, index: sourceIndex, count: count, unit: "笔收入", go: goToSource) }
                sourceHeader(source, color: color).frame(maxWidth: max(340, minimum * 2.4))
                if count > 1 { pager(1, index: sourceIndex, count: count, unit: "笔收入", go: goToSource) }
            }
            if pages.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(pages.indices, id: \.self) { i in
                            leafBand(source, range: pages[i], color: color)
                                .containerRelativeFrame(.horizontal).id(i)
                        }
                    }.scrollTargetLayout()
                }
                .scrollIndicators(.hidden).scrollTargetBehavior(.paging)
                .scrollPosition(id: $page).id(source.id)
                .onChange(of: pages.count) { page = 0 }
                HStack(spacing: 6) {
                    pager(-1, index: current, count: pages.count, unit: "页去向") { page = $0 }
                    Text("去向 \(pages[current].lowerBound + 1)–\(pages[current].upperBound) / \(source.leaves.count)")
                        .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                    pager(1, index: current, count: pages.count, unit: "页去向") { page = $0 }
                }
            } else if let indices = pages.first {
                leafBand(source, range: indices, color: color)
            }
        }
    }


    private func leafBand(_ source: IncomeTree.Source, range: Range<Int>, color: Color) -> some View {
        let linked = accounts.count <= layout.columns && !accounts.isEmpty && range.count == source.leaves.count
        let leaves = linked ? layout.ordered(source.leaves, accounts: accounts) : source.leaves
        return VStack(spacing: 0) {
            links(count: range.count, color: color)
            HStack(alignment: .top, spacing: MobileFlowLayout.gap) {
                ForEach(range, id: \.self) { index in
                    let leaf = leaves[index]
                    NavigationLink { IncomePlanner(income: source.tx) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(leaf.name).font(.footnote.bold()).lineLimit(2)
                            amount(leaf.cents)
                            if !leaf.note.isEmpty {
                                Text(leaf.note).font(.caption2).foregroundStyle(.primary.opacity(0.72)).lineLimit(2)
                            }
                            Text(leaf.status).font(.caption2.weight(.medium))
                                .foregroundStyle(leaf.attention ? Color(hex: colorScheme == .dark ? "#FFBC76" : "#994400") : .secondary)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(0.8)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 8)
                        .frame(width: layout.cardWidth, alignment: .leading)
                        .frame(maxHeight: .infinity, alignment: .topLeading)
                        .background(node(color, active: selected != nil && selected == leaf.destinationID))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("修改这笔收入的分配")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if linked {
                let targets = range.map { index in accounts.firstIndex { $0.id == leaves[index].destinationID } }
                links(count: range.count, color: color, targets: targets)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Only draw landing lines when the complete two rows fit. A line should
    /// never point at a different account after wrapping or paging.
    private func links(count: Int, color: Color, targets: [Int?]? = nil) -> some View {
        let grid = layout
        let targetCount = accounts.count
        return Canvas { context, size in
            let mid = size.height / 2
            for i in 0..<count {
                var from = size.width / 2
                var to = grid.center(i, of: count, in: size.width)
                if let targets {
                    guard let destination = targets[i] else { continue }
                    from = to
                    to = grid.center(destination, of: targetCount, in: size.width)
                    context.fill(Path(ellipseIn: CGRect(x: from - 2, y: 0, width: 4, height: 4)), with: .color(color))
                }
                var path = Path()
                path.move(to: CGPoint(x: from, y: 0))
                path.addCurve(to: CGPoint(x: to, y: size.height),
                              control1: CGPoint(x: from, y: mid), control2: CGPoint(x: to, y: mid))
                context.stroke(path, with: .color(color.opacity(0.75)), lineWidth: 1.35)
            }
        }
        .frame(height: targets == nil ? 17 : 25)
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    private func amount(_ cents: Int64) -> some View {
        Text(money(cents)).font(.subheadline.bold()).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.65).allowsTightening(true)
    }

    @ViewBuilder private var summary: some View {
        let linked = accounts.count <= layout.columns && tree.sources[sourceIndex].leaves.count <= layout.columns
        if !accounts.isEmpty {
            if !linked { Divider().padding(.vertical, 9) }
            let lines = accounts.reduce(1) { current, item in
                let b = item.branch
                return max(current, [b.retained, b.booked, b.outstanding, b.review].filter { $0 > 0 }.count)
            }
            VStack(spacing: MobileFlowLayout.gap) {
                ForEach(layout.pages(accounts.count), id: \.lowerBound) { indices in
                    HStack(alignment: .top, spacing: MobileFlowLayout.gap) {
                        ForEach(indices, id: \.self) { i in
                            accountNode(accounts[i], lines: lines)
                        }
                    }.fixedSize(horizontal: false, vertical: true)
                }
            }
            if let active = accounts.first(where: { $0.id == selected }) {
                accountDetail(active).padding(.top, 10)
            }
        }
        row {
            Label("账户分配合计", systemImage: "sum").font(.footnote.weight(.semibold))
            amount(totals.allocated)
            if !stacked { Spacer(minLength: 0) }
            Text("共 \(accounts.count) 个账户").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
        let other = describe([("待分配", totals.unassigned), ("草稿", totals.draft), ("待核对", totals.review)])
        if !other.isEmpty {
            Text("未计入合计 · " + other).font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        }
    }

    private func describe(_ items: [(String, Int64)]) -> String {
        items.filter { $0.1 > 0 }.map { $0.0 + " " + money($0.1) }.joined(separator: " · ")
    }

    private func settlement(_ branch: AllocationDashboard.Branch) -> [String] {
        [("留存", branch.retained), ("已转", branch.booked),
         ("待转", branch.outstanding), ("核对", branch.review)]
            .filter { $0.1 > 0 }.map { $0.0 + " " + money($0.1) }
    }

    private func accountNode(_ item: IncomeTree.Destination, lines: Int) -> some View {
        let branch = item.branch
        let tint = Color(hex: branch.tint)
        let active = selected == item.id
        return Button {
            change { selected = active ? nil : item.id }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 3) {
                    Image(systemName: "creditcard.fill").foregroundStyle(tint).font(.caption2)
                    Text(branch.name).font(.footnote.bold()).lineLimit(2).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Image(systemName: active ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                amount(branch.total)
                contributionBar(item)
                Text("\(item.sourceCount) 笔收入").font(.caption2).foregroundStyle(.secondary)
                Text(settlement(branch).joined(separator: "\n"))
                    .font(.caption2).foregroundStyle(.primary.opacity(0.75))
                    .lineLimit(lines, reservesSpace: true).minimumScaleFactor(0.72)
                    .monospacedDigit().allowsTightening(true)
            }
            .padding(.horizontal, 7).padding(.vertical, 8)
            .frame(width: layout.cardWidth, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(node(tint, active: active)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint(active ? "收起收入来源" : "展开全部收入来源")
        .accessibilityValue(active ? "已展开" : "已收起")
    }

    private func contributionBar(_ item: IncomeTree.Destination) -> some View {
        Canvas { context, size in
            var sum: Int64 = 0
            var left: CGFloat = 0
            for entry in item.entries {
                sum += entry.cents
                let right = size.width * CGFloat(sum) / CGFloat(max(1, item.branch.total))
                let rect = CGRect(x: left, y: 0, width: right - left, height: size.height)
                context.fill(Path(rect), with: .color(tone(entry.source)))
                left = right
            }
        }.frame(height: 4).clipShape(Capsule()).accessibilityHidden(true)
    }

    private func accountDetail(_ item: IncomeTree.Destination) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.branch.name + " · 收入来源").font(.footnote.bold())
            ForEach(item.entries) { entry in
                let source = tree.sources[entry.source]
                let leaf = source.leaves[entry.leaf]
                Divider()
                NavigationLink { IncomePlanner(income: source.tx) } label: {
                    row {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Circle().fill(tone(entry.source)).frame(width: 8, height: 8)
                                Text(source.tx.category).font(.subheadline.bold())
                                Text(source.tx.date).font(.caption).foregroundStyle(.secondary)
                            }
                            Text([source.account, source.tx.note, leaf.note].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if !stacked { Spacer(minLength: 0) }
                        VStack(alignment: stacked ? .leading : .trailing, spacing: 3) {
                            amount(entry.cents)
                            Text(leaf.status).font(.caption).foregroundStyle(.secondary)
                        }.layoutPriority(1)
                        if !stacked { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(10).background(node(Color(hex: item.branch.tint)))
    }

    @ViewBuilder private var independentPlans: some View {
        if !tree.independent.isEmpty {
            Divider().padding(.vertical, 10)
            row {
                let sum = tree.independent.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
                Text("另有 \(tree.independent.count) 笔独立补录计划 · " + money(sum) + "，未计入到账收入")
                    .foregroundStyle(.secondary).font(.caption).fixedSize(horizontal: false, vertical: true)
                if !(state.selectedTab == .assets && state.selectedAssetsSegment == .flow) {
                    Button("查看旧计划") { state.openAssetsFlow() }
                        .font(.caption.weight(.semibold)).frame(minHeight: 44).fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
