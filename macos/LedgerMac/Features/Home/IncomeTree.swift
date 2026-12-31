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

/// A partially filled row uses the same column size as every other row.
/// The connectors use the same centres as the buttons, including on the last page.
struct FlowGrid: Equatable {
    static let gap: CGFloat = 22
    static let minWidth: CGFloat = 202
    static let maxWidth: CGFloat = 292
    static let height: CGFloat = 56
    static func capacity(_ width: CGFloat) -> Int {
        max(1, min(5, Int(width / (minWidth + gap))))
    }

    let columns: Int
    let accountsPerRow: Int

    init(capacity: Int, sources: Int, accounts: Int) {
        let limit = max(1, capacity)
        let rows = max(1, (accounts + limit - 1) / limit)
        accountsPerRow = max(1, (accounts + rows - 1) / rows)
        columns = max(accountsPerRow, min(sources, limit))
    }

    func width(in available: CGFloat) -> CGFloat {
        max(1, min(Self.maxWidth, floor(available / CGFloat(columns) - Self.gap)))
    }

    func center(_ index: Int, count: Int, in available: CGFloat) -> CGFloat {
        available / 2 + (CGFloat(index) - CGFloat(count - 1) / 2) * (width(in: available) + Self.gap)
    }
}

struct FlowRow: Layout {
    let grid: FlowGrid

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = CGFloat(grid.columns) * (FlowGrid.maxWidth + FlowGrid.gap)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? ideal
        let cell = ProposedViewSize(width: grid.width(in: width), height: nil)
        let height = subviews.reduce(CGFloat.zero) { max($0, $1.sizeThatFits(cell).height) }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cell = ProposedViewSize(width: grid.width(in: bounds.width), height: nil)
        for (index, child) in subviews.enumerated() {
            let x = grid.center(index, count: subviews.count, in: bounds.width)
            child.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY), anchor: .top, proposal: cell)
        }
    }
}

extension View {
    func flowNode(_ tint: Color, fill: Double, border: Double, selected: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return padding(.horizontal, 11)
            .frame(maxWidth: .infinity)
            .frame(height: FlowGrid.height)
            .background(shape.fill(tint.opacity(fill)))
            .overlay(shape.strokeBorder(tint.opacity(selected ? 0.95 : border), lineWidth: selected ? 1.7 : 1))
            .contentShape(shape)
    }
}


extension IncomeTree {
    /// A single, fully assigned income can line its leaves up with the account totals.
    /// Preserve the original list for repeated purposes, drafts, or unassigned money.
    func alignedLeaves(in grid: FlowGrid) -> [Leaf]? {
        let destinations = distribution.destinations
        guard sources.count == 1, let source = sources.first, destinations.count > 1,
              destinations.count <= grid.accountsPerRow, destinations.count == source.leaves.count,
              destinations.allSatisfy({ $0.entries.count == 1 }) else { return nil }
        return destinations.map { source.leaves[$0.entries[0].leaf] }
    }
}

/// Sources and their allocations occupy two horizontal rows. Every source is
/// centred above its own run of cards, regardless of how many cards it has.
struct FlowBand {
    static let gap: CGFloat = 8
    static let groupGap: CGFloat = 20
    static let minimum: CGFloat = 118
    let counts: [Int]
    let card: CGFloat
    let extent: CGFloat
    let scrolls: Bool
    let starts: [CGFloat]

    init(counts: [Int], available: CGFloat) {
        let sizes = counts.map { max(1, $0) }
        self.counts = sizes
        let n = sizes.reduce(0, +)
        let gaps = CGFloat(n - sizes.count) * Self.gap + CGFloat(max(0, sizes.count - 1)) * Self.groupGap
        let width = min(FlowGrid.maxWidth, max(Self.minimum, floor((available - gaps) / CGFloat(max(1, n)))))
        card = width
        let used = CGFloat(n) * width + gaps
        extent = max(available, used)
        scrolls = used > available
        var cursor = (extent - used) / 2
        var origins: [CGFloat] = []
        for size in sizes {
            origins.append(cursor)
            cursor += CGFloat(size) * width + CGFloat(size - 1) * Self.gap + Self.groupGap
        }
        starts = origins
    }

    func span(_ source: Int) -> CGFloat {
        CGFloat(counts[source]) * (card + Self.gap) - Self.gap
    }
    func center(_ source: Int) -> CGFloat { starts[source] + span(source) / 2 }
    func position(_ source: Int, _ leaf: Int) -> CGFloat {
        starts[source] + card / 2 + CGFloat(leaf) * (card + Self.gap)
    }
}


struct IncomeTreeCard: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let tree: IncomeTree
    var compact = false
    @State private var available = 600
    private var columns: Int { FlowGrid.capacity(CGFloat(available)) }
    @State private var offset = 0
    @State private var expanded = false
    @State private var selection: String?

    private var accent: Color { state.accentColor(for: colorScheme) }

    private func tone(_ n: Int) -> Color { IncomeTree.sourceColor(n) }

    var body: some View {
        MacCard {
            VStack(spacing: 0) {
                if state.hideAmounts {
                    LabeledContent("资金流向", value: "已隐藏")
                        .accessibilityLabel("资金流向，金额已隐藏")
                } else {
                    treeBody
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: Int.self) { geo in
                max(1, Int(geo.size.width.rounded(.down)))
            } action: { width in available = width }
            .onChange(of: tree.title) { _, _ in offset = 0; expanded = false; selection = nil }
            .onChange(of: state.hideAmounts) { _, _ in selection = nil }
            .onChange(of: tree.distribution.destinations.map(\.id)) { _, ids in
                if let selection, !ids.contains(selection) { self.selection = nil }
            }
            .onChange(of: state.bookID) { _, _ in offset = 0; expanded = false; selection = nil }
            .onChange(of: tree.sources.count) { _, newCount in
                let safeCols = max(1, columns)
                let maxStart = (max(0, newCount - 1) / safeCols) * safeCols
                if offset > maxStart { offset = maxStart }
            }
        }
    }

    @ViewBuilder private var treeBody: some View {
        let count = tree.sources.count
        let safeCols = max(1, columns)
        let first = min(max(0, offset) / safeCols, max(0, count - 1) / safeCols) * safeCols
        let visible = Array(tree.sources.dropFirst(first).prefix(safeCols))
        let grid = FlowGrid(capacity: safeCols, sources: count, accounts: tree.distribution.destinations.count)
        let aligned = tree.alignedLeaves(in: grid)
        let canExpand = compact && visible.contains(where: { $0.leaves.count > 5 })
        HStack(spacing: 10) {
            Label("资金流向", systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
            Text(tree.title).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            if count > safeCols {
                HStack(spacing: 6) {
                    Button { offset = max(0, first - safeCols) } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                            .frame(width: 16, height: 14)
                    }
                    .adaptiveSecondaryButtonStyle()
                    .controlSize(.mini)
                    .disabled(first == 0).help("上一组来源").accessibilityLabel("上一组来源")
                    Text("\(first + 1)–\(first + visible.count) / \(count) 笔")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button { offset = first + safeCols } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .frame(width: 16, height: 14)
                    }
                    .adaptiveSecondaryButtonStyle()
                    .controlSize(.mini)
                    .disabled(first + safeCols >= count).help("下一组来源").accessibilityLabel("下一组来源")
                }
            }
            if compact {
                Button {
                    state.selectedSection = .distribution
                } label: {
                    MacCardHeaderLinkLabel("分配与核对", color: accent)
                }
                .buttonStyle(.plain)
            }
        }
        if count == 0 {
            Label("本期没有可分配的到账收入", systemImage: "tray").foregroundStyle(.secondary).padding(.vertical, 18)
        } else {
            VStack(spacing: 3) {
                Text("到账收入合计 · \(count) 笔").font(.caption.weight(.medium))
                Text(state.money(MoneyMath.fromCents(tree.total)))
                    .font(.title2.bold().monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(.white).padding(.horizontal, 24).padding(.vertical, 9)
            .background {
                if reduceTransparency {
                    RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color(hex: "#2B57C2"))
                } else {
                    RoundedRectangle(cornerRadius: 15, style: .continuous).fill(
                        LinearGradient(colors: [Color(hex: "#1E64C7"), Color(hex: "#5141BD")],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                }
            }
            .padding(.top, 4)
            let groups = visible.map { source in
                aligned ?? (compact && !expanded ? Array(source.leaves.prefix(5)) : source.leaves)
            }
            let band = FlowBand(counts: groups.map(\.count), available: CGFloat(available))
            let rows = horizontalBranches(visible, groups: groups, first: first, band: band)
            if band.scrolls {
                ScrollView(.horizontal) {
                    rows.padding(.bottom, 8)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .id("\(tree.title)-\(first)-\(state.bookID)")
                Label("左右滚动查看其余去向", systemImage: "arrow.left.and.right")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                rows.frame(minWidth: 0, maxWidth: .infinity)
            }
            if canExpand {
                Button(expanded ? "收起去向" : "展开全部去向") { expanded.toggle() }
                    .adaptiveSecondaryButtonStyle()
                    .controlSize(.small)
                    .padding(.top, 10)
            }
            AccountDistributionView(tree: tree, selection: $selection,
                                    connectSources: count == visible.count && !canExpand && !band.scrolls,
                                    grid: grid, aligned: aligned != nil, band: band)

        }
        if !tree.independent.isEmpty {
            Divider().padding(.vertical, 10)
            HStack {
                let sum = tree.independent.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
                Text("另有 \(tree.independent.count) 笔独立补录计划 · " + state.money(MoneyMath.fromCents(sum)) + "，未计入到账收入")
                    .foregroundStyle(.secondary).font(.caption)
                Spacer()
                if state.selectedSection != .assets {
                    Button {
                        state.openAssetsFlow()
                    } label: {
                        MacCardHeaderLinkLabel("查看旧计划", color: accent)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func horizontalBranches(_ sources: [IncomeTree.Source], groups: [[IncomeTree.Leaf]],
                                    first: Int, band: FlowBand) -> some View {
        let indexed = Array(sources.enumerated())
        return VStack(spacing: 0) {
            GeometryReader { proxy in
                let scrollOffset = band.scrolls ? proxy.frame(in: .scrollView(axis: .horizontal)).minX : 0
                let origin = CGFloat(available) / 2 - scrollOffset
                ForEach(indexed, id: \.element.id) { i, _ in
                    link(from: origin, to: band.center(i), height: proxy.size.height, color: tone(first + i))
                }
            }.frame(height: sources.count == 1 ? 12 : 26).allowsHitTesting(false).accessibilityHidden(true)
            HStack(alignment: .top, spacing: FlowBand.groupGap) {
                ForEach(indexed, id: \.element.id) { i, source in
                    sourceHeader(source, color: tone(first + i), narrow: band.span(i) < 178)
                        .frame(width: min(band.span(i), max(202, band.card)))
                        .frame(width: band.span(i))
                }
            }
            Canvas { context, size in
                for i in sources.indices {
                    let from = band.center(i)
                    for j in groups[i].indices {
                        let path = curve(from: from, to: band.position(i, j), height: size.height)
                        context.stroke(path, with: .color(tone(first + i).opacity(0.82)), lineWidth: 1.5)
                    }
                }
            }
            .frame(height: 22).allowsHitTesting(false).accessibilityHidden(true)
            HStack(spacing: FlowBand.groupGap) {
                ForEach(indexed, id: \.element.id) { i, source in
                    HStack(spacing: FlowBand.gap) {
                        ForEach(groups[i]) { leaf in
                            NavigationLink {
                                IncomePlanner(income: source.tx)
                            } label: {
                                destination(leaf, color: tone(first + i), narrow: band.card < 178)
                                    .frame(width: band.card)
                                    .macHoverHighlight(cornerRadius: 11)
                            }.buttonStyle(.plain)
                        }
                    }
                    .frame(width: band.span(i))
                }
            }
        }
        .frame(width: band.extent)
    }

    private func curve(from: CGFloat, to: CGFloat, height: CGFloat) -> Path {
        Path { p in
            p.move(to: CGPoint(x: from, y: 0))
            p.addCurve(to: CGPoint(x: to, y: height),
                       control1: CGPoint(x: from, y: height * 0.72),
                       control2: CGPoint(x: to, y: height * 0.22))
        }
    }

    private func link(from: CGFloat, to: CGFloat, height: CGFloat, color: Color) -> some View {
        curve(from: from, to: to, height: height)
            .stroke(color.opacity(0.85), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
    }

    private func sourceHeader(_ source: IncomeTree.Source, color: Color, narrow: Bool) -> some View {
        let tx = source.tx

        let label = [String(tx.date.suffix(5)), source.account, tx.note].filter { !$0.isEmpty }.joined(separator: " · ")
        return NavigationLink {
            IncomePlanner(income: tx)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: narrow ? 1 : 4) {
                    HStack(spacing: 5) {
                        Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(tx.category.isEmpty ? "收入" : tx.category).font(.headline).lineLimit(1)
                            .truncationMode(.middle).help(tx.category)
                        Spacer(minLength: 0)
                        if !narrow {
                            Text(state.money(tx.amount)).font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                                .lineLimit(1).minimumScaleFactor(0.74).layoutPriority(1)
                        }
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    if narrow {
                        Text(state.money(tx.amount)).font(.body.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Text(narrow && !tx.note.isEmpty ? tx.note : label)
                        .font(narrow ? .caption : .callout).foregroundStyle(.secondary).lineLimit(1).help(label)
                }
                .flowNode(color, fill: 0.13, border: 0.48)
                if source.discrepancy > 0 || source.wrongAccount || source.invalidDestination || source.draft {
                    VStack(alignment: .leading, spacing: 2) {
                        if source.discrepancy > 0 {
                            Text("超出收入 " + state.money(MoneyMath.fromCents(source.discrepancy)))
                        }
                        if source.wrongAccount { Text("来源账户待核对") }
                        if source.invalidDestination { Text("去向账户或金额待核对") }
                        if source.draft { Text("草稿预览 · 尚未确认").foregroundStyle(Color.secondary) }
                    }
                    .font(.caption.bold()).foregroundStyle(AppTheme.expenseColor)
                    .padding(.top, 6).padding(.leading, 7)
                }
            }
            .macHoverHighlight(cornerRadius: 11)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func destination(_ leaf: IncomeTree.Leaf, color: Color, narrow: Bool) -> some View {
        let selected = selection != nil && leaf.destinationID == selection
        let tint = selected ? accent : color
        let amount = state.money(MoneyMath.fromCents(leaf.cents))
        return VStack(alignment: .leading, spacing: narrow ? 1 : 4) {
            HStack(spacing: 4) {
                Text(leaf.name).font(.body.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if narrow {
                    Text(leaf.note).foregroundStyle(.secondary).font(.caption).lineLimit(1).layoutPriority(-1)
                } else {
                    Text(amount).font(.body.bold().monospacedDigit()).lineLimit(1)
                        .minimumScaleFactor(0.74).layoutPriority(1)
                }
            }
            if narrow {
                Text(amount).font(.body.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            }
            HStack(spacing: 4) {
                if !narrow {
                    Text(leaf.note).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                Text(leaf.status).fontWeight(.medium).foregroundStyle(leaf.attention ? AppTheme.warningColor : .secondary)
                    .lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
            }.font(.caption)
        }
        .flowNode(tint, fill: selected ? 0.16 : (colorScheme == .dark ? 0.095 : 0.055), border: 0.32, selected: selected)
        .help([leaf.name, amount, leaf.note, leaf.status].filter { !$0.isEmpty }.joined(separator: " · "))
    }
}
