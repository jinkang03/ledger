import Charts
import SwiftUI

private enum MacTrendStyle: String, CaseIterable {
    case line = "折线"
    case bar = "柱状"
}

private enum WideModule: LayoutValueKey { static let defaultValue = false }

/// Cards keep their natural heights. Each new card starts in the shortest column.
struct OverviewLayout: Layout {
    static func columns(_ width: CGFloat) -> Int { width < 804 ? 1 : (width < 1330 ? 2 : 3) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 900
        return CGSize(width: w, height: arrange(w, subviews, origin: nil))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(bounds.width, subviews, origin: bounds.origin)
    }
    private func arrange(_ width: CGFloat, _ views: Subviews, origin: CGPoint?) -> CGFloat {
        let count = Self.columns(width)
        let gap: CGFloat = 16
        var heights = Array(repeating: CGFloat.zero, count: count)
        let colWidth = max(0, width - CGFloat(count - 1) * gap) / CGFloat(count)
        for item in views {
            let wide = item[WideModule.self]
            let size = ProposedViewSize(width: wide ? width : colWidth, height: nil)
            let h = item.sizeThatFits(size).height
            guard h > 0.5 else { continue }
            let index = wide ? 0 : heights.indices.min(by: { heights[$0] < heights[$1] }) ?? 0
            let y = wide ? heights.max() ?? 0 : heights[index]
            if let origin {
                item.place(at: CGPoint(x: origin.x + CGFloat(index) * (colWidth + gap), y: origin.y + y),
                           anchor: .topLeading, proposal: size)
            }
            heights[index] = y + h + gap
            if wide { heights = Array(repeating: heights[index], count: count) }
        }
        return max(0, (heights.max() ?? 0) - gap)
    }
}

public struct MacHomeView: View {
    @Environment(MacAppState.self) private var appState
    @State private var activeBill: PlanResult.Bill?
    @State private var activeLoanCheck: LoanCheckTarget?
    @State private var impact: Transaction?
    @State private var editAfterDismiss: String?

    private struct LoanCheckTarget: Identifiable {
        let loanId: String
        let installmentId: String
        var id: String { loanId + ":" + installmentId }
    }
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    private var accent: Color { appState.accentColor(for: colorScheme) }
    @State private var scrubX: Double? = nil
    @State private var trendStyle: MacTrendStyle = .line
    @State private var scrubNetWorthLabel: String? = nil
    @State private var selectedExpenseSlice: String? = nil
    @State private var selectedIncomeSlice: String? = nil

    public init() {}

    public var body: some View {
        let isCompletelyEmpty = appState.document.transactions.isEmpty && appState.document.accounts.isEmpty
        let visibleModules = appState.homeModuleOrder.filter {
            !appState.hiddenHomeModules.contains($0) && ($0 != .netWorth || !appState.document.accounts.isEmpty)
        }
        let data = appState.overview(visibleModules)
        ScrollView {
            VStack(spacing: 18) {
                if isCompletelyEmpty {
                    EmptyMacOnboardingCard(
                        onImportFile: { appState.presentImportPanel() },
                        onSyncIPhone: { appState.selectedSection = .sync },
                        onAddAccount: { appState.activeSheet = .accountEditor(nil) },
                        onQuickRecord: { appState.activeSheet = .quickEntry(editing: nil, initialType: nil) }
                    )
                }

                OverviewLayout {
                    ForEach(visibleModules, id: \.self) { module in
                        if module == .breakdown && !appState.hideAmounts {
                            breakdownCard(title:"支出构成", rows:data.summary.countedTransactions, type:.expense, selection:$selectedExpenseSlice)
                                .contextMenu { moduleContextMenu }
                            breakdownCard(title:"收入构成", rows:data.summary.countedTransactions, type:.income, selection:$selectedIncomeSlice)
                                .contextMenu { moduleContextMenu }
                        } else {
                            VStack(spacing: 0) { moduleContent(module, data: data) }
                                .frame(maxWidth: .infinity)
                                .layoutValue(key: WideModule.self, value: module == .heroBalance || module == .allocationFlow)
                        }
                    }
                }
            }
            .frame(maxWidth: 1640)
            .padding(24)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 28)
        }
        .sheet(item:$activeBill) { bill in BillCheckSheet(bill:bill,confirmedRule:nil).macPanel() }
        .sheet(item:$activeLoanCheck) { target in
            BillCheckSheet(bill: nil, confirmedRule: nil, loanTarget: (target.loanId, target.installmentId)).macPanel()
        }
        .sheet(item:$impact,onDismiss: {
            if let id = editAfterDismiss, let tx = appState.document.transactions.first(where:{$0.id==id}) {
                appState.activeSheet = .quickEntry(editing:tx, initialType:nil)
            }
            editAfterDismiss=nil
        }) { tx in TransactionImpactSheet(transaction:tx) { editAfterDismiss=tx.id }.macPanel() }
        .onChange(of: appState.selectedYear) { _, _ in
            selectedExpenseSlice = nil; selectedIncomeSlice = nil; scrubX = nil; scrubNetWorthLabel = nil
        }
        .onChange(of: appState.selectedMonth) { _, _ in
            selectedExpenseSlice = nil; selectedIncomeSlice = nil; scrubX = nil; scrubNetWorthLabel = nil
        }
    }

    @ViewBuilder
    private func moduleContent(_ module: HomeModuleID, data: OverviewData) -> some View {
        Group {
        if appState.hideAmounts && module != .heroBalance {
            MacCard {
                LabeledContent(module.title, value: "已隐藏")
                    .accessibilityLabel(module.title + "，金额已隐藏")
            }
        } else {
            switch module {
            case .heroBalance:
                heroBalanceCard(summary: data.summary)

            case .allocationFlow:
                if let flow = data.flow {
                    IncomeTreeCard(tree: flow, compact: true)
                }
            case .trendChart:
                if data.monthly.isEmpty { quietCard("年度收支趋势", "该年度尚无实际数据") }
                else { trendChartCard(series: data.monthly) }
            case .breakdown: EmptyView()
            case .netWorth:
                if data.netWorth.isEmpty { quietCard("净资产走势", "请先添加账户并选择已开始的月份") }
                else { netWorthChartCard(series: data.netWorth) }
            case .budgetAlert:
                if let budget = data.budget { budgetAlertCard(overview: budget) }
            case .loans:
                if let loans = data.loans {
                    LoanOverviewCard(snapshot: loans) { loanId, installmentId in
                        activeLoanCheck = LoanCheckTarget(loanId: loanId, installmentId: installmentId)
                    }
                }
            case .recentTx:
                recentTransactionsCard(rows: data.recent)
            case .agenda:
                agendaCard(data: data)
            case .pace:
                if let stats = data.stats { paceCard(stats) }
            case .bigExpenses:
                if let stats = data.stats { rankedCard(stats, pending: false) }
            case .reimbursements:
                if let stats = data.stats { rankedCard(stats, pending: true) }
            }
        }
    }

        .contextMenu { moduleContextMenu }
    }

    @ViewBuilder
    private var moduleContextMenu: some View {
        Button {
            appState.activeSheet = .homeLayout
        } label: {
            Label("自定义总览板块顺序…", systemImage: "arrow.up.arrow.down")
        }
        Button {
            appState.selectedSection = .theme
        } label: {
            Label("切换软件主题…", systemImage: "paintpalette.fill")
        }
    }

    private func quietCard(_ title: String, _ message: String) -> some View {
        MacCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                Text(message).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Month Swipe Gesture

    private var rowLayout: AnyLayout {
        typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    }

    private func heroBalanceCard(summary: PeriodSummary) -> some View {
        let hidden = appState.hideAmounts
        let period = summary.month == 0 ? "全年" : "\(summary.month) 月"
        let caption = hidden || summary.balance >= 0 ? "结余" : "收支缺口"
        return MacCard(padding: 20) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(period + caption).font(.headline)
                        Text(MoneyMath.format(abs(summary.balance), hidden: hidden))
                            .font(.system(size: 27, weight: .bold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(!hidden && summary.balance < 0 ? AppTheme.expenseColor : Color.primary)
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .accessibilityLabel(hidden ? "金额已隐藏" : MoneyMath.format(summary.balance))
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Divider().frame(height: 42)
                    overviewFigure("收入", summary.income, color: AppTheme.incomeColor)
                    overviewFigure("净支出", summary.expense, color: AppTheme.expenseColor)
                    if summary.month > 0 {
                        NavigationLink {
                            MonthlyReview(year: summary.year, month: summary.month)
                        } label: {
                            Label("\(summary.month) 月总结", systemImage: "doc.text.magnifyingglass")
                        }
                        .adaptiveSecondaryButtonStyle()
                        .controlSize(.small)
                        .fixedSize()
                    }
                }
                if summary.year == LedgerDate.year(of: appState.today), summary.month == LedgerDate.month(of: appState.today),
                   let plan = appState.planResult {
                    Divider()
                    PaydayOverview(plan: plan)
                }
                let openIncomes = !hidden && appState.hiddenHomeModules.contains(.allocationFlow) ? summary.countedTransactions.filter {
                    $0.canDistribute(on: appState.today) && appState.document.allocationState($0) != .complete
                } : []
                if !openIncomes.isEmpty {
                    NavigationLink {
                        IncomeDistribution(onlyOpen: true, period: (summary.year, summary.month))
                    } label: {
                        Label("本期有 \(openIncomes.count) 笔收入待分配", systemImage: "arrow.triangle.branch")
                            .font(.caption.weight(.semibold))
                    }
                    .macTintedButtonStyle(accent)
                    .controlSize(.small)
                }
                if !hidden {
                    Divider()
                    rowLayout {
                        Text("\(summary.transactionCount) 笔计入统计")
                        if let rate = summary.savingsRate {
                            Text("储蓄率 " + String(format: "%.1f%%", rate)).monospacedDigit()
                        }
                        if summary.year < LedgerDate.year(of: appState.today)
                            || (summary.year == LedgerDate.year(of: appState.today) && summary.month > 0 && summary.month < LedgerDate.month(of: appState.today)) {
                            if let delta = summary.balanceDelta {
                                DeltaBadge(delta, prefix: summary.month == 0 ? "较上年" : "较上月")
                            }
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func overviewFigure(_ title: String, _ amount: Double, color: Color, icon: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon ?? (title == "收入" ? "arrow.down.left.circle.fill" : "arrow.up.right.circle.fill"))
                    .foregroundStyle(color).accessibilityHidden(true)
                Text(title).foregroundStyle(.secondary)
            }.font(.caption.weight(.medium))
            Text(appState.money(amount)).font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityLabel(appState.hideAmounts ? "金额已隐藏" : appState.money(amount))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func agendaCard(data: OverviewData) -> some View {
        MacCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(data.isCurrentMonth ? "账单日程" : "已记固定账单与还款").font(.headline)
                    Spacer()
                    if data.isCurrentMonth {
                        NavigationLink {
                            BillAgendaList()
                        } label: {
                            MacCardHeaderLinkLabel("全部", color: accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if data.isCurrentMonth {
                    if let error = appState.planError {
                        Text(error).foregroundStyle(.secondary)
                    } else if appState.planResult == nil {
                        ProgressView("正在更新日程")
                    } else if data.agenda.isEmpty {
                        Text("本月没有待核对账单").font(.subheadline).foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            Button("管理固定账单") { appState.activeSheet = .templatesAndRecurring }
                                .adaptiveSecondaryButtonStyle()
                                .controlSize(.small)
                            NavigationLink("查看贷款计划") { LoanList() }
                                .adaptiveSecondaryButtonStyle()
                                .controlSize(.small)
                        }
                    } else {
                        ForEach(data.agenda.prefix(3)) { bill in
                            Button { activeBill = bill } label: { BillPreview(bill: bill) }
                                .buttonStyle(.plain)
                        }
                        let agendaFooterLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                            : AnyLayout(HStackLayout(spacing: 8))
                        agendaFooterLayout {
                            if data.agenda.count > 3 {
                                Text("另有 \(data.agenda.count - 3) 项待核对").font(.caption).foregroundStyle(.secondary)
                            }
                            if typeSize < .xxLarge { Spacer(minLength: 4) }
                            HStack(spacing: 8) {
                                NavigationLink("贷款计划") { LoanList() }
                                    .buttonStyle(.plain)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(accent)
                                Text("·").font(.caption).foregroundStyle(.tertiary)
                                Button("固定账单") { appState.activeSheet = .templatesAndRecurring }
                                    .buttonStyle(.plain)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(accent)
                            }
                        }
                    }
                } else {
                    if data.posted.isEmpty {
                        Text("所选期间暂无已记固定账单或还款").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        ForEach(data.posted.prefix(3)) { tx in
                            Button { impact = tx } label: {
                                LabeledContent {
                                    Text(appState.money(tx.amount)).monospacedDigit()
                                } label: {
                                    Text(tx.date + " · " + tx.category).lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .macHoverHighlight(cornerRadius: 8)
                            }.buttonStyle(.plain)
                        }
                        Text("按入账日统计，共 \(data.posted.count) 笔，展示最近三笔。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func paceCard(_ stats: DashboardMetrics) -> some View {
        MacCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("消费节奏").font(.headline)
                if let daily = stats.dailyNet {
                    rowLayout {
                        overviewFigure("日均净支出", daily, color: .primary, icon: "waveform.path.ecg")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("有支出记录").font(.caption).foregroundStyle(.secondary)
                            Text("\(stats.expenseDays) / \(stats.elapsed) 天")
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .monospacedDigit()
                        }
                    }
                    if let peak = stats.peak {
                        Divider()
                        Button {
                            appState.jumpToLedger(ignorePeriod: true)
                            appState.ledgerFilter.fromDate = peak.day
                            appState.ledgerFilter.throughDate = peak.day
                        } label: {
                            HStack {
                                Text("净支出最高日 · " + peak.day).font(.subheadline).lineLimit(1)
                                Spacer()
                                Text(appState.cash(peak.cents)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                            .macHoverHighlight(cornerRadius: 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Text("日均按所选期间已经过去的自然日计算。未记账的日期可能仍有消费。")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("所选期间尚未开始").foregroundStyle(.secondary)
                }
            }
        }
    }

    private func rankedCard(_ stats: DashboardMetrics, pending: Bool) -> some View {
        let items = pending ? stats.pending : stats.biggest
        return MacCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(pending ? "待报销" : "大额支出 · 前三笔").font(.headline)
                if items.isEmpty {
                    Text(pending ? "本期支出暂无待报销款项" : "本期暂无净额为正的支出").foregroundStyle(.secondary)
                } else {
                    if pending {
                        LabeledContent("未回款 · \(items.count) 笔", value: appState.cash(stats.pendingTotal))
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    ForEach(items.prefix(3)) { item in expenseLink(item) }
                    if items.count > 3 {
                        DisclosureGroup("其余 \(items.count - 3) 笔") {
                            ForEach(items.dropFirst(3)) { item in expenseLink(item) }
                        }
                    }
                    Text(pending ? "按原支出所属期间列示，回款核对至今天。" : "原支出减去本期已到账的关联退款和报销。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func expenseLink(_ item: DashboardMetrics.Item) -> some View {
        let tx = item.transaction
        return Button { impact = tx } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tx.category).font(.subheadline.weight(.medium))
                    Text(tx.date).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(appState.cash(item.cents)).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .macHoverHighlight(cornerRadius: 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    // MARK: - Interactive Monthly Trend (Fixed Side-by-Side Bar + Line Chart)

    private func trendChartCard(series: [MonthlyPoint]) -> some View {
        let activeMonth: Int? = scrubX.map { min(12, max(1, Int($0.rounded()))) }
        let activePoint = activeMonth.flatMap { m in series.first(where: { $0.month == m }) }
        let highlightMonth = activeMonth ?? (appState.selectedMonth > 0 ? appState.selectedMonth : nil)

        return MacCard(padding: 20) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(String(appState.selectedYear))年收支趋势").font(.headline)
                        if let p = activePoint {
                            Text("\(p.month)月  收 \(MoneyMath.format(p.income, hidden: appState.hideAmounts)) · 支 \(MoneyMath.format(p.expense, hidden: appState.hideAmounts)) · 结余 \(MoneyMath.format(p.balance, signed: true, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(accent)
                        } else {
                            HStack(spacing: 12) {
                                Label("收入", systemImage: "circle.fill").font(.caption).foregroundStyle(AppTheme.incomeColor)
                                Label("支出", systemImage: "circle.fill").font(.caption).foregroundStyle(AppTheme.expenseColor)
                            }
                        }
                    }
                    Spacer()
                    Picker("图表", selection: $trendStyle) {
                        ForEach(MacTrendStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .labelsHidden().help("切换趋势图样式")
                    .frame(width: 112)
                }

                Chart {
                    if trendStyle == .line {
                        ForEach(series) { point in
                            let xPos = Double(point.month)
                            AreaMark(x: .value("月份", xPos), y: .value("收入", point.income), series: .value("类型", "收入"))
                                .foregroundStyle(LinearGradient(colors: [AppTheme.incomeColor.opacity(0.18), AppTheme.incomeColor.opacity(0.01)], startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.linear)
                            LineMark(x: .value("月份", xPos), y: .value("收入", point.income), series: .value("类型", "收入"))
                                .foregroundStyle(AppTheme.incomeColor)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .interpolationMethod(.linear)
                            LineMark(x: .value("月份", xPos), y: .value("支出", point.expense), series: .value("类型", "支出"))
                                .foregroundStyle(AppTheme.expenseColor)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .interpolationMethod(.linear)
                            if point.month == highlightMonth {
                                PointMark(x: .value("月份", xPos), y: .value("收入", point.income)).foregroundStyle(AppTheme.incomeColor).symbolSize(48)
                                PointMark(x: .value("月份", xPos), y: .value("支出", point.expense)).foregroundStyle(AppTheme.expenseColor).symbolSize(48)
                            }
                        }
                    } else {
                        // Explicit side-by-side numeric x-offsets with fixed bar width so bars always render crisply
                        ForEach(series) { point in
                            let isHL = (highlightMonth == nil || highlightMonth == point.month)
                            if point.income > 0 {
                                BarMark(
                                    x: .value("月份", Double(point.month) - 0.17),
                                    y: .value("收入", point.income),
                                    width: .fixed(10)
                                )
                                .foregroundStyle(AppTheme.incomeColor.opacity(isHL ? 1.0 : 0.45))
                                .cornerRadius(4)
                            }
                            if point.expense != 0 {
                                BarMark(
                                    x: .value("月份", Double(point.month) + 0.17),
                                    y: .value("支出", point.expense),
                                    width: .fixed(10)
                                )
                                .foregroundStyle((point.expense < 0 ? AppTheme.refundColor : AppTheme.expenseColor).opacity(isHL ? 1.0 : 0.45))
                                .cornerRadius(4)
                            }
                        }
                    }
                    if let m = highlightMonth {
                        RuleMark(x: .value("选中月份", Double(m)))
                            .foregroundStyle(accent.opacity(0.25))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    }
                }
                .chartXScale(domain: 0.4...12.6)
                .chartXAxis {
                    AxisMarks(values: (1...12).map(Double.init)) { value in
                        AxisValueLabel { if let m = value.as(Double.self) { Text("\(Int(m))月").font(.caption2) } }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3])).foregroundStyle(Color.primary.opacity(0.1))
                        AxisValueLabel { if let v = value.as(Double.self) { Text(shortAxis(v)).font(.caption2).monospacedDigit() } }
                    }
                }
                .chartXSelection(value: $scrubX)
                .frame(height: 175)
            }
        }
    }

    private func breakdownCard(title: String, rows: [Transaction], type: TransactionType, selection: Binding<String?>) -> some View {
        let slices = LedgerCalculator.categoryBreakdown(rows: rows, type: type)
        let grandTotal = slices.reduce(0.0) { $0 + $1.amount }
        let focused = selection.wrappedValue.flatMap { name in slices.first(where: { $0.name == name }) }

        return MacCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    if let f = focused {
                        Button {
                            appState.jumpToLedger(category: f.name, type: type == .income ? .income : .expense)
                        } label: {
                            MacCardHeaderLinkLabel("查看明细", color: accent)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if slices.isEmpty {
                    Text("当前周期没有\(type.title)记录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 132, alignment: .center)
                } else {
                    HStack(spacing: 18) {
                        ZStack {
                            Chart(slices) { slice in
                                let vis = CategoryVisuals.resolve(category: slice.name, type: type, customStyles: appState.document.categoryStyles)
                                let isFocused = focused?.name == slice.name
                                let dim = focused != nil && !isFocused
                                SectorMark(
                                    angle: .value("金额", slice.amount),
                                    innerRadius: .ratio(0.62),
                                    outerRadius: isFocused ? .inset(0) : .inset(5),
                                    angularInset: 2
                                )
                                .cornerRadius(4)
                                .foregroundStyle(vis.color.opacity(dim ? 0.30 : 1.0))
                            }
                            .frame(width: 136, height: 136)
                            .animation(.spring(response: 0.3, dampingFraction: 0.78), value: selection.wrappedValue)

                            VStack(spacing: 2) {
                                Text(focused?.name ?? (type == .expense ? "总支出" : "总收入"))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text(MoneyMath.format(focused?.amount ?? grandTotal, hidden: appState.hideAmounts))
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .minimumScaleFactor(0.7)
                                    .lineLimit(1)
                                if let f = focused {
                                    Text("\(Int((f.share * 100).rounded()))% · \(f.count)笔")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 78)
                        }

                        VStack(spacing: 7) {
                            ForEach(slices.prefix(5)) { slice in
                                let vis = CategoryVisuals.resolve(category: slice.name, type: type, customStyles: appState.document.categoryStyles)
                                let isFocused = focused?.name == slice.name
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                        selection.wrappedValue = isFocused ? nil : slice.name
                                    }
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: vis.icon)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(vis.color)
                                            .frame(width: 18)
                                        Text(slice.name)
                                            .font(.subheadline.weight(isFocused ? .bold : .regular))
                                            .lineLimit(1)
                                        Spacer()
                                        Text(MoneyMath.format(slice.amount, hidden: appState.hideAmounts))
                                            .font(.subheadline.weight(.semibold))
                                            .monospacedDigit()
                                        Text("\(Int((slice.share * 100).rounded()))%")
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                            .frame(width: 34, alignment: .trailing)
                                    }
                                    .padding(.vertical, 3)
                                    .padding(.horizontal, 6)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isFocused ? vis.color.opacity(0.14) : Color.clear))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private func netWorthChartCard(series: [NetWorthPoint]) -> some View {
        let active = scrubNetWorthLabel.flatMap { lbl in series.first(where: { $0.label == lbl }) }
        let latest = series.last?.netWorth ?? 0
        let first = series.first?.netWorth ?? 0
        let growth = MoneyMath.round2(latest - first)

        return MacCard(padding: 20) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("净资产走势（近 12 个月）").font(.headline)
                        if let p = active {
                            Text("\(String(p.year))年\(p.month)月末  净资产 \(MoneyMath.format(p.netWorth, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(accent)
                        } else {
                            Text("区间累计变化 \(MoneyMath.format(growth, signed: true, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(growth >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor)
                        }
                    }
                    Spacer()
                    MoneyText(active?.netWorth ?? latest, hidden: appState.hideAmounts, size: 20, weight: .bold, color: accent)
                }

                Chart(series) { point in
                    AreaMark(x: .value("月份", point.label), y: .value("净资产", point.netWorth))
                        .foregroundStyle(LinearGradient(colors: [accent.opacity(0.28), accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.linear)
                    LineMark(x: .value("月份", point.label), y: .value("净资产", point.netWorth))
                        .foregroundStyle(accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.linear)
                    if let active, active.id == point.id {
                        PointMark(x: .value("月份", point.label), y: .value("净资产", point.netWorth))
                            .foregroundStyle(accent).symbolSize(54)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3])).foregroundStyle(Color.primary.opacity(0.1))
                        AxisValueLabel { if let v = value.as(Double.self) { Text(shortAxis(v)).font(.caption2).monospacedDigit() } }
                    }
                }
                .chartXSelection(value: $scrubNetWorthLabel)
                .frame(height: 155)
            }
        }
    }

    private func budgetAlertCard(overview: BudgetOverview) -> some View {
        MacCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("预算进度").font(.headline)
                    Spacer(minLength: 4)
                    if let daily = overview.dailyAllowance, let days = overview.daysRemaining {
                        Text("余\(days)天 · 日均 \(MoneyMath.format(daily, hidden: appState.hideAmounts))")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Button {
                        appState.selectedSection = .budget
                    } label: {
                        MacCardHeaderLinkLabel("管理", color: accent)
                    }
                    .buttonStyle(.plain)
                }

                if overview.totalBudget > 0 {
                    let isOverTotal = overview.remaining < 0
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(overview.usesCustomTotalBudget ? "月度总预算" : "总预算汇总")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(Int((overview.ratio * 100).rounded()))% · \(MoneyMath.format(overview.totalSpent, hidden: appState.hideAmounts)) / \(MoneyMath.format(overview.totalBudget, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(isOverTotal ? AppTheme.expenseColor : .secondary)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(isOverTotal ? AppTheme.expenseColor : (overview.ratio >= 0.8 ? AppTheme.warningColor : accent))
                                    .frame(width: geo.size.width * min(max(overview.ratio, 0), 1))
                            }
                        }
                        .frame(height: 7)
                    }
                    if !overview.items.isEmpty {
                        Divider()
                    }
                }

                if overview.items.isEmpty && overview.totalBudget <= 0 {
                    Text("尚未设置预算，点击右上角「管理」即可设置月度总预算或分类预算。")
                        .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 18)
                } else {
                    ForEach(overview.items.prefix(5)) { item in
                        let vis = CategoryVisuals.resolve(category: item.name, type: .expense, customStyles: appState.document.categoryStyles)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Image(systemName: vis.icon).font(.caption.weight(.semibold)).foregroundStyle(vis.color)
                                Text(item.name).font(.subheadline.weight(.medium))
                                Spacer()
                                Text(item.budget > 0
                                     ? "\(item.percent)% · \(MoneyMath.format(item.spent, hidden: appState.hideAmounts)) / \(MoneyMath.format(item.budget, hidden: appState.hideAmounts))"
                                     : "\(MoneyMath.format(item.spent, hidden: appState.hideAmounts)) · 未设预算")
                                    .font(.caption).monospacedDigit()
                                    .foregroundStyle(item.isOver ? AppTheme.expenseColor : .secondary)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.08))
                                    Capsule()
                                        .fill(item.isOver ? AppTheme.expenseColor : (item.isWarning ? AppTheme.warningColor : vis.color))
                                        .frame(width: geo.size.width * min(max(item.ratio, 0), 1))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                }
            }
        }
    }

    private func recentTransactionsCard(rows: [Transaction]) -> some View {
        MacCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("最近流水").font(.headline)
                    Spacer()
                    Button {
                        appState.jumpToLedger()
                    } label: {
                        MacCardHeaderLinkLabel("全部明细", color: accent)
                    }
                    .buttonStyle(.plain)
                }

                if rows.isEmpty {
                    Text("当前周期暂无记账记录")
                        .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 18)
                } else {
                    ForEach(rows) { tx in
                        let acc = appState.document.account(by: tx.accountId)
                        let toAcc = tx.toAccountId.flatMap { appState.document.account(by: $0) }
                        Button {
                            appState.activeSheet = .quickEntry(editing: tx, initialType: nil)
                        } label: {
                            MacTransactionRowView(
                                transaction: tx,
                                accountName: acc?.name ?? "未知账户",
                                toAccountName: toAcc?.name,
                                accountTint: acc?.tint ?? "#8e8e93",
                                hideAmounts: appState.hideAmounts,
                                customStyles: appState.document.categoryStyles
                            )
                        }
                        .buttonStyle(.plain)
                        if tx.id != rows.last?.id { Divider() }
                    }
                }
            }
        }
    }

    private func shortAxis(_ value: Double) -> String {
        let v = abs(value)
        let sign = value < 0 ? "-" : ""
        if v >= 10000 {
            let wan = v / 10000
            return sign + (wan >= 10 ? String(format: "%.0f万", wan) : String(format: "%.1f万", wan))
        }
        if v >= 1000 { return sign + String(format: "%.1f千", v / 1000) }
        return sign + String(format: "%.0f", v)
    }
}

// MARK: - Mac Home Module Reorder & Visibility Editor Sheet

public struct MacHomeLayoutSheet: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    private var accent: Color { appState.accentColor(for: colorScheme) }

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自定义总览板块顺序").font(.title3.weight(.bold))
                    Text("拖拽行或点击上下箭头调整顺序，也可开关滑块控制板块显示与隐藏。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("恢复默认") {
                    appState.resetHomeLayout()
                }
                .adaptiveSecondaryButtonStyle()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .adaptivePrimaryButtonStyle()
            }
            .padding(18)

            Divider()

            List {
                ForEach(Array(appState.homeModuleOrder.enumerated()), id: \.element.id) { index, module in
                    let isVisible = !appState.hiddenHomeModules.contains(module)
                    HStack(spacing: 12) {
                        Image(systemName: "line.3.horizontal")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)

                        Image(systemName: module.systemImage)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(isVisible ? accent : .secondary)
                            .frame(width: 24)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(module.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isVisible ? .primary : .secondary)
                            Text(module.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        HStack(spacing: 6) {
                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    appState.moveHomeModule(module, by: -1)
                                }
                            } label: {
                                Image(systemName: "chevron.up")
                                    .frame(width: 16, height: 14)
                            }
                            .adaptiveSecondaryButtonStyle()
                            .controlSize(.mini)
                            .disabled(index == 0)
                            .help("上移")

                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    appState.moveHomeModule(module, by: 1)
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                                    .frame(width: 16, height: 14)
                            }
                            .adaptiveSecondaryButtonStyle()
                            .controlSize(.mini)
                            .disabled(index == appState.homeModuleOrder.count - 1)
                            .help("下移")
                        }

                        Toggle("", isOn: Binding(
                            get: { isVisible },
                            set: { _ in appState.toggleHomeModule(module) }
                        ))
                        .labelsHidden()
                        .accessibilityLabel(module.title)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }
                .onMove { source, destination in
                    appState.moveHomeModules(from: source, to: destination)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
        .frame(width: 540, height: 480)
        .ledgerToastOverlay()
    }
}

struct OverviewData {
    let summary: PeriodSummary
    let monthly: [MonthlyPoint]
    let netWorth: [NetWorthPoint]
    let budget: BudgetOverview?
    let recent: [Transaction]
    let agenda: [PlanResult.Bill]
    let posted: [Transaction]
    let isCurrentMonth: Bool
    let stats: DashboardMetrics?
    let flow: IncomeTree?
    let loans: LoanOverviewSnapshot?

    @MainActor init(state: AppState, visible: [HomeModuleID]) {
        let year = state.selectedYear, month = state.selectedMonth
        let today = state.today, doc = state.document
        let show = Set(visible)
        let financial: Set<HomeModuleID> = state.hideAmounts ? [] : show
        let scoped = state.desktopCache.overviewLedger(doc, year: year, month: month)
        let period = LedgerCalculator.periodSummary(year: year, month: month, in: scoped, asOf: today)
        summary = period
        flow = financial.contains(.allocationFlow) ? state.incomeTree : nil
        loans = financial.contains(.loans) ? LoanOverviewSnapshot(doc: doc, plan: state.planResult, today: today) : nil
        let last = LedgerCalculator.chartEnd(year: year, month: 0, today: today)
        let end = LedgerCalculator.chartEnd(year: year, month: month, today: today)
        monthly = financial.contains(.trendChart) && last > 0
            ? Array(state.desktopCache.monthlySeries(doc, year: year, today: today).prefix(last)) : []
        netWorth = financial.contains(.netWorth) && end > 0 && !doc.accounts.isEmpty
            ? LedgerCalculator.netWorthSeries(endingYear: year, endingMonth: end, in: doc, asOf: today) : []
        budget = financial.contains(.budgetAlert)
            ? LedgerCalculator.budgetOverview(year: year, month: month, in: scoped, now: LedgerDate.date(from: today) ?? Date(), asOf: today) : nil
        let latest = financial.contains(.recentTx)
            ? LedgerCalculator.dashboardRecent(in: scoped, year: year, month: month, today: today) : []
        if latest.contains(where: { $0.reimburseStatus != nil || $0.reimbursedAmount != nil }) {
            let credits = state.desktopSettlement.credits
            recent = latest.map { credits.display($0) }
        } else {
            recent = latest
        }
        let current = year == LedgerDate.year(of: today) && month == LedgerDate.month(of: today)
        isCurrentMonth = current
        agenda = financial.contains(.agenda) && current
            ? (state.planResult?.scheduled ?? []).filter { $0.isOverdue || $0.effectiveMonth == LedgerDate.yearMonth(of: today) } : []
        posted = financial.contains(.agenda) && !current
            ? period.countedTransactions.filter { $0.fixedRule != nil || $0.paymentKey != nil } : []
        stats = financial.isDisjoint(with: [.pace, .bigExpenses, .reimbursements]) ? nil
            : DashboardMetrics(summary: period, today: today, ledger: doc)
    }
}

private struct BillPreview: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var colorScheme
    let bill: PlanResult.Bill
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: bill.isOverdue ? "exclamationmark.circle" : "calendar")
                .foregroundStyle(bill.isOverdue ? AppTheme.warningColor : state.accentColor(for: colorScheme))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(bill.title).font(.subheadline.weight(.medium))
                Text(bill.date + " · " + bill.sourceLabel + (bill.affectsReserve ? " · 已预留" : "") + (bill.isOverdue ? " · 逾期" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text(state.cash(bill.cents)).font(.subheadline.weight(.semibold)).monospacedDigit()
                .accessibilityLabel(state.hideAmounts ? "金额已隐藏" : state.cash(bill.cents))
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .macHoverHighlight(cornerRadius: 8)
        .contentShape(Rectangle())
    }
}

struct BillAgendaList: View {
    @Environment(AppState.self) private var state
    @State private var active: PlanResult.Bill?
    @State private var done: HandledBill?
    @State private var activeLoanEntry: PaidLoanEntry?

    private struct HandledBill: Identifiable {
        let rule: RecurringRule
        let month: String
        let transaction: Transaction?
        let skipped: Bool
        var id: String { rule.id + "-" + month }
    }

    private struct PaidLoanEntry: Identifiable {
        let loan: Loan
        let item: PlanResult.Instalment
        let tx: Transaction
        var id: String { item.id }
    }

    private var handled: [HandledBill] {
        var result = [HandledBill]()
        let index = Dictionary(state.document.transactions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for rule in state.document.recurringRules where rule.enabled {
            let states = rule.periodStates ?? [:]
            if !states.isEmpty {
                for (month, record) in states {
                    guard record.status == .confirmed || record.status == .skipped else { continue }
                    let tx = record.txId.flatMap { index[$0] }
                    result.append(HandledBill(rule: rule, month: month, transaction: tx, skipped: record.status == .skipped))
                }
            } else if let legacyMonth = rule.lastHandledMonth, !legacyMonth.isEmpty {
                let legacyTx = state.document.transactions.first { $0.fixedRule == rule.id && $0.fixedPeriodMonth == legacyMonth }
                result.append(HandledBill(rule: rule, month: legacyMonth, transaction: legacyTx, skipped: legacyTx == nil))
            }
        }
        return result.sorted { $0.month == $1.month ? $0.id < $1.id : $0.month > $1.month }
    }

    private var paidLoanEntries: [PaidLoanEntry] {
        guard let plan = state.planResult else { return [] }
        let byPayKey = Dictionary(
            state.document.transactions.compactMap { tx -> (String, Transaction)? in
                guard let key = tx.paymentKey, state.document.isEffectiveLoanPayment(tx, asOf: state.today) else { return nil }
                return (key, tx)
            },
            uniquingKeysWith: { a, _ in a }
        )
        var list: [PaidLoanEntry] = []
        for debt in plan.loans {
            guard let loan = state.document.plan.loans.first(where: { $0.id == debt.id }) else { continue }
            for inst in debt.items where inst.paid {
                if let tx = byPayKey[inst.id] {
                    list.append(PaidLoanEntry(loan: loan, item: inst, tx: tx))
                }
            }
        }
        return list.sorted { $0.tx.date > $1.tx.date }
    }

    var body: some View {
        let items = handled
        let paidLoans = paidLoanEntries
        let overlaps = ScheduleOverlapDetector.existingLoanRecurringOverlaps(in: state.document, asOf: state.today)
        List {
            if !overlaps.isEmpty {
                Section {
                    ForEach(overlaps.indices, id: \.self) { idx in
                        let hit = overlaps[idx]
                        VStack(alignment: .leading, spacing: 4) {
                            Label("检测到疑似重复安排（请人工核对）", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.warningColor)
                            Text(state.hideAmounts
                                 ? "贷款计划与固定账单在 \(hit.date) 存在同账户同金额重叠，建议核对以免重复预留。"
                                 : "贷款「\(hit.loan.name)」与固定账单「\(hit.rule.title)」在 \(hit.date) 同账户同金额（\(state.cash(hit.cents))）重叠，建议暂停或删除其中一处以免重复预留。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("逾期及未来 62 天的安排") {
                if let error = state.planError { Text(error) }
                else if let plan = state.planResult {
                    if plan.scheduled.isEmpty { Text("暂无待核对项目").foregroundStyle(.secondary) }
                    ForEach(plan.scheduled) { bill in
                        Button { active = bill } label: { BillPreview(bill: bill) }.buttonStyle(.plain)
                    }
                } else { ProgressView() }
            }
            if !items.isEmpty {
                Section("固定账单处理记录") {
                    ForEach(items) { entry in
                        Button { done = entry } label: {
                            LabeledContent(entry.month + " · " + entry.rule.title, value: entry.skipped ? "已跳过" : "已入账")
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .macHoverHighlight(cornerRadius: 6)
                    }
                }
            }
            if !paidLoans.isEmpty {
                Section("贷款已还记录") {
                    ForEach(paidLoans.prefix(12)) { entry in
                        Button { activeLoanEntry = entry } label: {
                            LabeledContent {
                                Text(state.cash(entry.item.cents)).monospacedDigit()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.loan.name)
                                    Text("实扣 \(entry.tx.date) · 计划 \(entry.item.date)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .macHoverHighlight(cornerRadius: 6)
                    }
                }
            }
            Section("管理入口") {
                Button("管理固定账单（工资、房租、宽带等）") { state.activeSheet = .templatesAndRecurring }
                NavigationLink("查看贷款与分期计划") { LoanList() }
                NavigationLink("发薪预留与系统通知状态") { PlanSettings() }
            }
        }
        .navigationTitle("账单日程")
        .sheet(item: $active) { bill in Group {  BillCheckSheet(bill: bill, confirmedRule: nil) }.macPanel() }
        .sheet(item: $done) { entry in Group { 
            BillCheckSheet(bill: nil, confirmedRule: (rule: entry.rule, month: entry.month, tx: entry.transaction)) }.macPanel()
        }
        .sheet(item: $activeLoanEntry) { entry in Group { 
            BillCheckSheet(bill: nil, confirmedRule: nil, loanTarget: (entry.loan.id, entry.item.id)) }.macPanel()
        }
    }
}
