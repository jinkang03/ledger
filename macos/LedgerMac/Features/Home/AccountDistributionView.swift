import SwiftUI

extension IncomeTree {
    static func sourceColor(_ index: Int) -> Color {
        let palette = [Color.teal, .indigo, .orange, .pink, .blue, .purple]
        return palette[index % palette.count]
    }
}

/// The upper tree may be paged or collapsed. The lower totals always cover the entire period.
struct AccountDistributionView: View {
    @Environment(AppState.self) private var state
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let tree: IncomeTree
    @Binding var selection: String?
    let connectSources: Bool
    let grid: FlowGrid
    var aligned = false
    var band: FlowBand? = nil
    @Environment(\.colorScheme) private var scheme
    private var summary: IncomeTree.Distribution { tree.distribution }
    private var accounts: [IncomeTree.Destination] { summary.destinations }
    private var accent: Color { state.accentColor(for: scheme) }
    private var columns: Int { grid.accountsPerRow }
    private func money(_ cents: Int64) -> String { state.money(MoneyMath.fromCents(cents)) }

    var body: some View {
        VStack(spacing: 0) {
            if !accounts.isEmpty {
                if connectSources && accounts.count <= columns && accounts.reduce(0, { $0 + $1.entries.count }) <= 9 {
                    convergence
                } else {
                    Divider().padding(.vertical, 11)
                }
                VStack(spacing: 8) {
                    ForEach(0..<((accounts.count + columns - 1) / columns), id: \.self) { row in
                        FlowRow(grid: grid) {
                            ForEach(accounts.dropFirst(row * columns).prefix(columns)) { target in
                                accountButton(target)
                            }
                        }
                    }
                }
            }
            totals.padding(.top, 12)
            if let selection, let target = accounts.first(where: { $0.id == selection }) {
                DistributionEntries(tree: tree, target: target, progress: status(target.branch))
                    .id(selection)
                    .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Sparse trees can show the lines directly. In a paged tree the coloured strips
    /// represent even those incomes whose branches are currently off screen.
    private var convergence: some View {
        let destinations = accounts
        let sourceCount = tree.sources.count
        let focus = selection
        let straight = aligned
        return Canvas { context, size in
            guard sourceCount > 0, !destinations.isEmpty else { return }
            for (index, target) in destinations.enumerated() {
                for entry in target.entries {
                    let y = grid.center(index, count: destinations.count, in: size.width)
                    let x: CGFloat
                    if straight {
                        x = y
                    } else if let band, band.counts.indices.contains(entry.source) {
                        x = band.position(entry.source, entry.leaf)
                    } else {
                        x = grid.center(entry.source, count: sourceCount, in: size.width)
                    }
                    let emphasized = focus == target.id
                    let opacity = emphasized ? 0.95 : (focus == nil ? 0.54 : 0.12)
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: 1))
                    path.addCurve(to: CGPoint(x: y, y: size.height),
                                  control1: CGPoint(x: x, y: size.height * 0.65),
                                  control2: CGPoint(x: y, y: size.height * 0.35))
                    let color = IncomeTree.sourceColor(entry.source).opacity(opacity)
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: emphasized ? 2.5 : 1.6, lineCap: .round))
                    if !straight { context.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: 0, width: 5, height: 5)), with: .color(color)) }
                }
            }
        }
        .frame(height: aligned || (tree.sources.count == 1 && accounts.count == 1) ? 15 : 34)
        .padding(.top, aligned ? 0 : 4).allowsHitTesting(false).accessibilityHidden(true)
    }

    private func accountButton(_ target: IncomeTree.Destination) -> some View {
        let branch = target.branch
        let selected = selection == target.id
        let tint = Color(hex: branch.tint)
        let progress = status(branch)
        let total = money(branch.total)
        let description = "\(branch.name)，分配合计 \(total)，来自 \(target.sourceCount) 笔收入，" + progress
        return Button {
            selection = selected ? nil : target.id
        } label: {
            VStack(spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: "creditcard.fill").font(.callout).foregroundStyle(tint).accessibilityHidden(true)
                    Text(branch.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(total).font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.74).layoutPriority(1)
                    Image(systemName: selected ? "chevron.up" : "chevron.down")
                        .font(.caption2.bold()).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                HStack(spacing: 4) {
                    Text("\(target.sourceCount) 笔").fixedSize()
                    Spacer(minLength: 0)
                    ViewThatFits(in: .horizontal) {
                        Text(progress).fixedSize()
                        Text(shortStatus(branch)).lineLimit(1).minimumScaleFactor(0.82)
                    }
                }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.bottom, 3)
            .flowNode(selected ? accent : tint, fill: selected ? 0.16 : 0.07, border: 0.35, selected: selected)
            .background {
                if reduceTransparency {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(nsColor: .controlBackgroundColor))
                }
            }
            .overlay(alignment: .bottom) { sourceStrip(target).padding(.horizontal, 11).padding(.bottom, 5) }
            .macHoverHighlight(cornerRadius: 11)
        }
        .buttonStyle(.plain).help(description)
        .accessibilityIdentifier("flow.account." + target.id)
        .accessibilityLabel(description)
        .accessibilityHint(selected ? "收起分配明细" : "展开分配明细")
    }

    private func shortStatus(_ branch: AllocationDashboard.Branch) -> String {
        if branch.review > 0 { return "待核对 " + money(branch.review) }
        if branch.outstanding > 0 { return "待转 " + money(branch.outstanding) }
        if branch.retained > 0 && branch.booked > 0 { return "已转及留存" }
        return status(branch)
    }


    private func status(_ branch: AllocationDashboard.Branch) -> String {
        var pieces: [String] = []
        for (title, amount) in [("待核对", branch.review), ("待转", branch.outstanding),
                                ("已转", branch.booked), ("留存", branch.retained)] where amount > 0 {
            pieces.append(title + " " + money(amount))
        }
        return pieces.joined(separator: " · ")
    }

    private func sourceStrip(_ target: IncomeTree.Destination) -> some View {
        Canvas { context, size in
            guard target.branch.total > 0 else { return }
            var start: CGFloat = 0
            var cents: Int64 = 0
            for entry in target.entries {
                cents += entry.cents
                let end = size.width * CGFloat(cents) / CGFloat(target.branch.total)
                context.fill(Path(CGRect(x: start, y: 0, width: end - start, height: size.height)),
                             with: .color(IncomeTree.sourceColor(entry.source)))
                start = end
            }
        }
        .frame(height: 3).clipShape(Capsule()).accessibilityHidden(true)
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: 6) {
            if accounts.isEmpty { Divider().padding(.bottom, 4) }
            HStack(spacing: 7) {
                Label("账户分配合计", systemImage: "sum").font(.subheadline.weight(.semibold))
                Text(money(summary.allocated)).font(.headline.monospacedDigit())
                Spacer(minLength: 4)
                if !accounts.isEmpty {
                    Text("共 \(accounts.count) 个账户 · 点击账户查看来源")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if summary.unassigned > 0 || summary.draft > 0 || summary.review > 0 {
                Text(remainder).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var remainder: String {
        var texts: [String] = []
        if summary.unassigned > 0 { texts.append("待分配 " + money(summary.unassigned)) }
        if summary.draft > 0 { texts.append("草稿待确认 " + money(summary.draft)) }
        if summary.review > 0 { texts.append("异常计划涉及收入 " + money(summary.review) + "，核对后计入") }
        return texts.joined(separator: "   ·   ")
    }
}

private struct DistributionEntries: View {
    @Environment(AppState.self) private var state
    let tree: IncomeTree
    let target: IncomeTree.Destination
    let progress: String
    @State private var showAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()
            HStack {
                Text(target.branch.name + " · 分配明细").font(.headline)
                Spacer()
                Text("\(target.entries.count) 条分配").font(.caption).foregroundStyle(.secondary)
            }
            Text(progress).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            LazyVStack(spacing: 2) {
                ForEach(target.entries.prefix(showAll ? target.entries.count : 5)) { item in
                    entry(item)
                }
            }
            if target.entries.count > 5 {
                Button(showAll ? "收起明细" : "查看全部 \(target.entries.count) 条分配") { showAll.toggle() }
                    .adaptiveSecondaryButtonStyle().controlSize(.small)
            }
        }
    }

    private func entry(_ item: IncomeTree.Contribution) -> some View {
        let source = tree.sources[item.source]
        let leaf = source.leaves[item.leaf]
        let tx = source.tx
        return NavigationLink {
            IncomePlanner(income: tx)
        } label: {
            HStack(spacing: 10) {
                Circle().fill(IncomeTree.sourceColor(item.source)).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 3) {
                    Text([tx.category, tx.note].filter { !$0.isEmpty }.joined(separator: " · ")).fontWeight(.medium).lineLimit(2)
                    Text([tx.date, source.account, leaf.note].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Text(leaf.status).foregroundStyle(.secondary).font(.callout)
                Text(state.money(MoneyMath.fromCents(item.cents))).font(.headline.monospacedDigit()).fixedSize()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(7).macHoverHighlight(cornerRadius: 9).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("查看这笔收入的分配")
    }
}
