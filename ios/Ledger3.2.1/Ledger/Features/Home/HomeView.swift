import SwiftUI
import Charts

private enum TrendChartStyle: String, CaseIterable {
    case line = "折线"
    case bar = "柱状"
}

private struct LoanCheckTarget: Identifiable {
    let loanId: String
    let installmentId: String
    var id: String { loanId + "#" + installmentId }
}

public struct HomeView: View {
    @Environment(AppState.self) private var appState
    @State private var scrubX: Double? = nil
    @State private var trendStyle: TrendChartStyle = .line
    @State private var scrubNetWorthIndex: Double? = nil
    @State private var breakdownType: TransactionType = .expense
    @State private var selectedSliceName: String? = nil

    @State private var activeBill: PlanResult.Bill?
    @State private var activeLoanCheck: LoanCheckTarget?
    @State private var impact: Transaction?
    @State private var editAfterDismiss: String?
    @State private var showCalendar = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color { appState.accentColor(for: colorScheme) }

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let visibleModules = state.homeModuleOrder.filter { !state.hiddenHomeModules.contains($0) }
        let data = state.overview(visibleModules)
        let years = Array(Set(state.cachedSummary.years + [state.selectedYear])).sorted(by: >)
        let isCompletelyEmpty = state.document.transactions.isEmpty && state.document.accounts.isEmpty
        NavigationStack {
            ZStack {
                AmbientBackground()

                ScrollView {
                    LazyVStack(spacing: 16) {
                        PeriodPickerBar(
                            year: $state.selectedYear,
                            month: $state.selectedMonth,
                            availableYears: years
                        )
                        .onChange(of: state.selectedYear) { _, _ in
                            selectedSliceName = nil
                            scrubNetWorthIndex = nil
                            scrubX = nil
                            state.syncPeriodToFilter()
                        }
                        .onChange(of: state.selectedMonth) { _, _ in
                            selectedSliceName = nil
                            scrubNetWorthIndex = nil
                            scrubX = nil
                            state.syncPeriodToFilter()
                        }

                        if isCompletelyEmpty {
                            NavigationLink { MoneyGuide() } label: {
                                Label("首次使用 · 按我的习惯设置", systemImage: "wand.and.stars")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(appState.onAccentForeground(for: colorScheme))
                                    .frame(maxWidth: .infinity, minHeight: 32)
                            }
                            .buttonStyle(.glassProminent)
                            EmptyLedgerOnboardingCard(
                                onImportFile: { state.showFileImporter = true },
                                onAddAccount: { state.activeSheet = .accountEditor(nil) },
                                onQuickRecord: { state.activeSheet = .quickEntry(editing: nil, initialType: nil) }
                            )
                        }

                        ForEach(isCompletelyEmpty ? [] : visibleModules) { module in
                            moduleView(module, data: data)
                                .contextMenu {
                                    Button("自定义总览", systemImage: "square.grid.2x2") { state.activeSheet = .homeLayout }
                                }
                        }
                        Button {
                            state.activeSheet = .homeLayout
                        } label: {
                            Label("自定义总览", systemImage: "slider.horizontal.3")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 6)
                                .frame(minHeight: 30)
                        }
                        .buttonStyle(.glass)
                        .padding(.top, 4)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 144)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("总览")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    QuickEntryButton(inToolbar: true, iconOnly: typeSize.isAccessibilitySize)
                        .fixedSize()
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Haptics.selection()
                        state.hideAmounts.toggle()
                    } label: {
                        Image(systemName: state.hideAmounts ? "eye.slash" : "eye")
                    }
                    .accessibilityLabel(state.hideAmounts ? "显示金额" : "隐藏金额")
                    Menu {
                        Button("自定义总览", systemImage: "square.grid.2x2") { state.activeSheet = .homeLayout }
                        NavigationLink { BookManager() } label: {
                            Label("切换账本 · " + state.currentName, systemImage: "books.vertical")
                        }
                        NavigationLink { MoneyGuide() } label: {
                            Label("按我的习惯记账", systemImage: "wand.and.stars")
                        }
                        NavigationLink { FinanceReport() } label: { Label("收支报告", systemImage: "chart.bar") }
                        Button("记账日历", systemImage: "calendar") { showCalendar = true }
                        Button("设置", systemImage: "gearshape") { state.activeSheet = .settings }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("总览选项")
                }
            }
            .sheet(item: $activeBill) { bill in BillCheckSheet(bill: bill, confirmedRule: nil) }
            .sheet(item: $activeLoanCheck) { target in
                BillCheckSheet(bill: nil, confirmedRule: nil, loanTarget: (target.loanId, target.installmentId))
            }
            .sheet(item: $impact, onDismiss: {
                defer { editAfterDismiss = nil }
                if state.isUnlocked, let id = editAfterDismiss,
                   let current = state.document.transactions.first(where: { $0.id == id }) {
                    state.activeSheet = .quickEntry(editing: current, initialType: nil)
                }
            }) { tx in
                TransactionImpactSheet(transaction: tx) { editAfterDismiss = tx.id }
            }
            .sheet(isPresented: $showCalendar, onDismiss: {
                if state.isUnlocked && state.calendarDate != nil { state.activeSheet = .quickEntry(editing: nil, initialType: nil) }
            }) { LedgerCalendar() }
        }
    }

    @ViewBuilder
    private func moduleView(_ module: HomeModuleID, data: OverviewData) -> some View {
        if appState.hideAmounts && module != .heroBalance && module != .recentTx && module != .agenda {
            LedgerCard {
                LabeledContent(module.title, value: "已隐藏")
                    .accessibilityLabel(module.title + "，金额已隐藏")
            }
        } else {
            switch module {
            case .heroBalance:
                heroBalanceCard(summary: data.summary)
                    .simultaneousGesture(monthSwipeGesture)
            case .allocationFlow:
                if let flow = data.flow {
                    IncomeTreeCard(tree: flow, compact: true)
                }
            case .loans:
                if let loans = data.loans {
                    LoanOverviewCard(snapshot: loans) { loanId, installmentId in
                        activeLoanCheck = LoanCheckTarget(loanId: loanId, installmentId: installmentId)
                    }
                }
            case .trendChart:
                if data.monthly.isEmpty { quietCard("年度收支趋势", "该年度尚无实际数据") }
                else { trendChartCard(series: data.monthly) }
            case .breakdown:
                breakdownCard(rows: data.summary.countedTransactions)
            case .netWorth:
                if data.netWorth.isEmpty { quietCard("净资产走势", "请先添加账户并选择已开始的月份") }
                else { netWorthChartCard(series: data.netWorth) }
            case .budgetAlert:
                if let budget = data.budget { budgetAlertCard(overview: budget) }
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

    private func quietCard(_ title: String, _ message: String) -> some View {
        LedgerCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                Text(message).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Month Swipe Gesture

    private var monthSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 44, coordinateSpace: .local)
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) * 1.6 else { return }
                Haptics.selection()
                let delta = value.translation.width < 0 ? 1 : -1
                appState.stepPeriod(by: delta)
            }
    }

    private var rowLayout: AnyLayout {
        typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    }

    private func heroBalanceCard(summary: PeriodSummary) -> some View {
        let hidden = appState.hideAmounts
        let period = summary.month == 0 ? "全年" : "\(summary.month) 月"
        let caption = hidden || summary.balance >= 0 ? "结余" : "收支缺口"
        return LedgerCard(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(period + caption).font(.headline)
                    Spacer()
                    Text(appState.currentName).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(MoneyMath.format(abs(summary.balance), hidden: hidden))
                    .font(.largeTitle.bold()).monospacedDigit()
                    .foregroundStyle(!hidden && summary.balance < 0 ? AppTheme.expenseColor : Color.primary)
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .accessibilityLabel(hidden ? "金额已隐藏" : MoneyMath.format(summary.balance))
                rowLayout {
                    overviewFigure("收入", summary.income, color: AppTheme.incomeColor, systemImage: "arrow.down.left.circle.fill")
                    overviewFigure("净支出", summary.expense, color: AppTheme.expenseColor, systemImage: "arrow.up.right.circle.fill")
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
                        HStack(spacing: 8) {
                            Label("本期有 \(openIncomes.count) 笔收入待分配", systemImage: "arrow.triangle.branch")
                                .font(.subheadline.weight(.medium))
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                }
                if summary.month > 0 {
                    NavigationLink {
                        MonthlyReview(year: summary.year, month: summary.month)
                    } label: {
                        HStack(spacing: 8) {
                            Label("\(summary.month) 月总结", systemImage: "doc.text.magnifyingglass")
                                .font(.subheadline.weight(.medium))
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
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

    private func overviewFigure(_ title: String, _ amount: Double, color: Color, systemImage: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .foregroundStyle(color).accessibilityHidden(true)
                }
                Text(title).foregroundStyle(.secondary)
            }.font(.caption.weight(.medium))
            Text(appState.money(amount)).font(.title3.weight(.semibold))
                .monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityLabel(appState.hideAmounts ? "金额已隐藏" : appState.money(amount))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func agendaCard(data: OverviewData) -> some View {
        LedgerCard {
            VStack(alignment: .leading, spacing: 12) {
                rowLayout {
                    Text(data.isCurrentMonth ? "账单日程" : "已记固定账单与还款").font(.headline)
                    if typeSize < .xxLarge { Spacer(minLength: 4) }
                    if data.isCurrentMonth {
                        NavigationLink { BillAgendaList() } label: {
                            CardHeaderActionLabel("全部", color: accent)
                        }
                    }
                }
                if data.isCurrentMonth {
                    if let error = appState.planError {
                        Text(error).foregroundStyle(.secondary)
                    } else if appState.planResult == nil {
                        ProgressView("正在更新日程")
                    } else if data.agenda.isEmpty {
                        Text("本月没有待核对账单").foregroundStyle(.secondary)
                        let emptyActionLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 16))
                        emptyActionLayout {
                            Button {
                                appState.activeSheet = .templatesAndRecurring
                            } label: {
                                Text("管理固定账单")
                                    .frame(minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            NavigationLink {
                                LoanList()
                            } label: {
                                Text("查看贷款计划")
                                    .frame(minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                        }
                        .font(.subheadline.weight(.medium))
                    } else {
                        ForEach(data.agenda.prefix(3)) { bill in
                            Button { activeBill = bill } label: { BillPreview(bill: bill) }
                                .buttonStyle(.plain)
                        }
                        let agendaFooterLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 8))
                        agendaFooterLayout {
                            if data.agenda.count > 3 {
                                Text("另有 \(data.agenda.count - 3) 项待核对").font(.caption).foregroundStyle(.secondary)
                            }
                            if typeSize < .xxLarge { Spacer(minLength: 4) }
                            HStack(spacing: 8) {
                                NavigationLink {
                                    LoanList()
                                } label: {
                                    Text("贷款计划")
                                        .font(.caption.weight(.medium))
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                Text("·").font(.caption).foregroundStyle(.tertiary)
                                Button {
                                    appState.activeSheet = .templatesAndRecurring
                                } label: {
                                    Text("固定账单")
                                        .font(.caption.weight(.medium))
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                            }
                        }
                    }
                } else {
                    if data.posted.isEmpty {
                        Text("所选期间暂无已记固定账单或还款").foregroundStyle(.secondary)
                    } else {
                        ForEach(data.posted.prefix(3)) { tx in
                            Button { impact = tx } label: {
                                HStack(spacing: 6) {
                                    LabeledContent {
                                        Text(appState.money(tx.amount)).monospacedDigit()
                                    } label: {
                                        Text(tx.date + " · " + tx.category).lineLimit(1)
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        Text("按入账日统计，共 \(data.posted.count) 笔，展示最近三笔。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func paceCard(_ stats: DashboardMetrics) -> some View {
        LedgerCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("消费节奏").font(.headline)
                if let daily = stats.dailyNet {
                    rowLayout {
                        overviewFigure("日均净支出", daily, color: .primary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("有支出记录").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                            Text("\(stats.expenseDays) / \(stats.elapsed) 天").font(.title3.weight(.semibold)).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let peak = stats.peak {
                        Divider()
                        Button {
                            appState.jumpToLedger(ignorePeriod: true)
                            appState.ledgerFilter.fromDate = peak.day
                            appState.ledgerFilter.throughDate = peak.day
                        } label: {
                            HStack(spacing: 6) {
                                LabeledContent {
                                    Text(appState.cash(peak.cents)).monospacedDigit()
                                } label: {
                                    Text("净支出最高日 · " + peak.day).lineLimit(1)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(minHeight: 44)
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
        return LedgerCard {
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
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    // MARK: - Interactive Monthly Trend (Fixed Side-by-Side Bar + Line Chart)

    private func trendChartCard(series: [MonthlyPoint]) -> some View {
        let activeMonth: Int? = scrubX.map { min(series.count, max(1, Int($0.rounded()))) }
        let activePoint = activeMonth.flatMap { m in series.first(where: { $0.month == m }) }
        let highlightMonth = activeMonth ?? ((1...max(1, series.count)).contains(appState.selectedMonth) ? appState.selectedMonth : nil)
        let xTicks: [Double] = {
            let preferred: [Double] = typeSize >= .xxLarge
                ? [1.0, 4.0, 8.0, 12.0]
                : [1.0, 3.0, 5.0, 7.0, 9.0, 12.0]
            return preferred.filter { $0 <= Double(series.count) }
        }()

        return LedgerCard {
            VStack(alignment: .leading, spacing: 12) {
                rowLayout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(String(appState.selectedYear))年收支趋势")
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if let p = activePoint {
                            Text("\(p.month)月  收 \(MoneyMath.format(p.income, hidden: appState.hideAmounts)) · 支 \(MoneyMath.format(p.expense, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        } else {
                            HStack(spacing: 10) {
                                Label("收入", systemImage: "circle.fill").font(.caption2).foregroundStyle(AppTheme.incomeColor)
                                Label("支出", systemImage: "circle.fill").font(.caption2).foregroundStyle(AppTheme.expenseColor)
                            }
                        }
                    }
                    if typeSize < .xxLarge { Spacer(minLength: 8) }
                    Picker("图表形态", selection: $trendStyle) {
                        ForEach(TrendChartStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .frame(maxWidth: typeSize >= .xxLarge ? .infinity : 136)
                    .onChange(of: trendStyle) { _, _ in scrubX = nil }
                }

                Chart {
                    if trendStyle == .line {
                        ForEach(series) { point in
                            let xPos = Double(point.month)
                            LineMark(
                                x: .value("月份", xPos),
                                y: .value("收入", point.income),
                                series: .value("类型", "收入")
                            )
                            .foregroundStyle(AppTheme.incomeColor)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .interpolationMethod(.linear)

                            LineMark(
                                x: .value("月份", xPos),
                                y: .value("支出", point.expense),
                                series: .value("类型", "支出")
                            )
                            .foregroundStyle(AppTheme.expenseColor)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .interpolationMethod(.linear)

                            if point.month == highlightMonth || series.count == 1 {
                                PointMark(x: .value("月份", xPos), y: .value("收入", point.income))
                                    .foregroundStyle(AppTheme.incomeColor).symbolSize(44)
                                PointMark(x: .value("月份", xPos), y: .value("支出", point.expense))
                                    .foregroundStyle(AppTheme.expenseColor).symbolSize(44)
                            }
                        }
                    } else {
                        // Explicit side-by-side numeric x-offsets with fixed bar width so bars ALWAYS render crisply!
                        ForEach(series) { point in
                            let isHL = (highlightMonth == nil || highlightMonth == point.month)
                            if point.income > 0 {
                                BarMark(
                                    x: .value("月份", Double(point.month) - 0.17),
                                    y: .value("收入", point.income),
                                    width: .fixed(7)
                                )
                                .foregroundStyle(AppTheme.incomeColor.opacity(isHL ? 1.0 : 0.45))
                                .cornerRadius(3.5)
                            }
                            if point.expense != 0 {
                                BarMark(
                                    x: .value("月份", Double(point.month) + 0.17),
                                    y: .value("支出", point.expense),
                                    width: .fixed(7)
                                )
                                .foregroundStyle((point.expense < 0 ? AppTheme.refundColor : AppTheme.expenseColor).opacity(isHL ? 1.0 : 0.45))
                                .cornerRadius(3.5)
                            }
                        }
                    }

                    if let m = highlightMonth {
                        RuleMark(x: .value("选中月份", Double(m)))
                            .foregroundStyle(accent.opacity(0.25))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    }
                }
                .chartXScale(domain: 0.35...(Double(series.count) + 0.65))
                .chartXAxis {
                    AxisMarks(values: xTicks) { value in
                        AxisValueLabel(anchor: .top) {
                            if let m = value.as(Double.self) {
                                Text("\(Int(m))月")
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .fixedSize()
                                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                            .foregroundStyle(Color.primary.opacity(0.1))
                        AxisValueLabel {
                            if let v = value.as(Double.self) {
                                Text(shortAxis(v))
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            }
                        }
                    }
                }
                .chartXSelection(value: $scrubX)
                .onChange(of: activeMonth) { oldVal, newVal in
                    if newVal != nil && newVal != oldVal && !reduceMotion { Haptics.selection() }
                }
                .padding(.trailing, 8)
                .frame(height: 185)
            }
        }
    }

    // MARK: - Interactive Category Breakdown Donut

    private func breakdownCard(rows: [Transaction]) -> some View {
        let slices = LedgerCalculator.categoryBreakdown(rows: rows, type: breakdownType)
        let grandTotal = slices.reduce(0.0) { $0 + $1.amount }
        let focusedSlice = selectedSliceName.flatMap { name in slices.first(where: { $0.name == name }) }

        return LedgerCard {
            VStack(alignment: .leading, spacing: 14) {
                rowLayout {
                    Text(breakdownType == .expense ? "支出构成" : "收入构成")
                        .font(.headline)
                        .lineLimit(1)
                    if typeSize < .xxLarge { Spacer(minLength: 8) }
                    Picker("构成类型", selection: $breakdownType) {
                        Text("支出").tag(TransactionType.expense)
                        Text("收入").tag(TransactionType.income)
                    }
                    .pickerStyle(.segmented)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .frame(maxWidth: typeSize >= .xxLarge ? .infinity : 136)
                    .onChange(of: breakdownType) { _, _ in selectedSliceName = nil }
                }

                if breakdownType == .expense && rows.contains(where: { $0.isExpenseOffset }) {
                    Text("构成只统计净额为正的分类。跨期退款会使图中合计与本期净支出不同。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if slices.isEmpty {
                    Text("暂无净额为正的\(breakdownType.title)分类")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 20)
                } else {
                    VStack(alignment: .center, spacing: 16) {
                        ZStack {
                            Chart(slices) { slice in
                                let vis = CategoryVisuals.resolve(category: slice.name, type: breakdownType, customStyles: appState.document.categoryStyles)
                                let isFocused = focusedSlice?.name == slice.name
                                let dim = focusedSlice != nil && !isFocused
                                SectorMark(
                                    angle: .value("金额", slice.amount),
                                    innerRadius: .ratio(0.62),
                                    outerRadius: isFocused ? .inset(0) : .inset(5),
                                    angularInset: 2
                                )
                                .cornerRadius(5)
                                .foregroundStyle(vis.displayColor(for: colorScheme).opacity(dim ? 0.30 : 1.0))
                            }
                            .frame(width: 152, height: 152)
                            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.78), value: selectedSliceName)

                            VStack(spacing: 2) {
                                Text(focusedSlice?.name ?? (breakdownType == .expense ? "正额合计" : "总收入"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Text(MoneyMath.format(focusedSlice?.amount ?? grandTotal, hidden: appState.hideAmounts))
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .minimumScaleFactor(0.65)
                                    .lineLimit(1)
                                if let f = focusedSlice {
                                    Text("\(Int((f.share * 100).rounded()))% · \(f.count)笔")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                            }
                            .dynamicTypeSize(...DynamicTypeSize.large)
                            .frame(width: 88)
                        }

                        VStack(spacing: 4) {
                            ForEach(slices.prefix(5)) { slice in
                                let vis = CategoryVisuals.resolve(category: slice.name, type: breakdownType, customStyles: appState.document.categoryStyles)
                                let sliceColor = vis.displayColor(for: colorScheme)
                                let isFocused = focusedSlice?.name == slice.name
                                Button {
                                    Haptics.selection()
                                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                                        selectedSliceName = isFocused ? nil : slice.name
                                    }
                                } label: {
                                    rowLayout {
                                        HStack(spacing: 7) {
                                            Image(systemName: vis.icon)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(sliceColor)
                                                .frame(width: 18)
                                            Text(slice.name)
                                                .font(.subheadline.weight(isFocused ? .bold : .regular))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                        }
                                        if typeSize < .xxLarge { Spacer(minLength: 6) }
                                        HStack(spacing: 6) {
                                            Text(MoneyMath.format(slice.amount, hidden: appState.hideAmounts))
                                                .font(.subheadline.weight(.semibold))
                                                .monospacedDigit()
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.75)
                                                .foregroundStyle(.primary)
                                            Text("\(Int((slice.share * 100).rounded()))%")
                                                .font(.caption)
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .frame(minWidth: 38, alignment: .trailing)
                                                .fixedSize(horizontal: true, vertical: false)
                                        }
                                    }
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 44)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isFocused ? sliceColor.opacity(0.14) : Color.clear))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }

                            if slices.count > 5 {
                                Text("其余 \(slices.count - 5) 项")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 8)
                                    .padding(.top, 2)
                            }
                        }
                    }

                    if let focused = focusedSlice {
                        rowLayout {
                            Text("已选中「\(focused.name)」(\(focused.count) 笔)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if typeSize < .xxLarge { Spacer(minLength: 4) }
                            Button {
                                Haptics.selection()
                                appState.jumpToLedger(category: focused.name, type: breakdownType == .income ? .income : .expense)
                                appState.ledgerFilter.throughDate = appState.today
                            } label: {
                                HStack(spacing: 3) {
                                    Text("查看该分类明细")
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Net Worth Growth Curve

    private func netWorthChartCard(series: [NetWorthPoint]) -> some View {
        let activeIdx: Int? = scrubNetWorthIndex.map { min(max(0, Int($0.rounded())), max(0, series.count - 1)) }
        let active: NetWorthPoint? = activeIdx.flatMap { series.indices.contains($0) ? series[$0] : nil }
        let latest = series.last?.netWorth ?? 0
        let first = series.first?.netWorth ?? 0
        let growth = MoneyMath.round2(latest - first)
        let xTicks: [Double] = {
            guard series.count > 1 else { return [0] }
            let last = series.count - 1
            if series.count == 12 {
                return typeSize >= .xxLarge ? [0, 4, 8, 11] : [0, 2, 4, 6, 8, 11]
            }
            return [0, Double(last / 2), Double(last)]
        }()

        return LedgerCard {
            VStack(alignment: .leading, spacing: 12) {
                rowLayout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("净资产走势")
                            .font(.headline)
                            .lineLimit(1)
                        if let p = active {
                            Text("\(String(p.year))年\(p.month)月  净资产 \(MoneyMath.format(p.netWorth, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        } else {
                            Text("近 12 个月 · 区间变化 \(MoneyMath.format(growth, signed: true, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(growth >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    if typeSize < .xxLarge { Spacer(minLength: 8) }
                    MoneyText(active?.netWorth ?? latest, hidden: appState.hideAmounts, size: 17, weight: .bold, color: accent)
                }

                Chart(Array(series.enumerated()), id: \.element.id) { idx, point in
                    let xPos = Double(idx)
                    AreaMark(x: .value("序号", xPos), y: .value("净资产", point.netWorth))
                        .foregroundStyle(LinearGradient(colors: [accent.opacity(0.28), accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.linear)
                    LineMark(x: .value("序号", xPos), y: .value("净资产", point.netWorth))
                        .foregroundStyle(accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.linear)
                    if let activeIdx, activeIdx == idx {
                        PointMark(x: .value("序号", xPos), y: .value("净资产", point.netWorth))
                            .foregroundStyle(accent)
                            .symbolSize(52)
                    }
                }
                .chartXScale(domain: -0.7...(Double(max(1, series.count - 1)) + 0.75))
                .chartXAxis {
                    AxisMarks(values: xTicks) { value in
                        AxisValueLabel(anchor: .top) {
                            if let d = value.as(Double.self) {
                                let i = Int(d.rounded())
                                if series.indices.contains(i) {
                                    Text(series[i].label)
                                        .font(.caption2)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .fixedSize()
                                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                                }
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3])).foregroundStyle(Color.primary.opacity(0.1))
                        AxisValueLabel {
                            if let v = value.as(Double.self) {
                                Text(shortAxis(v))
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            }
                        }
                    }
                }
                .chartXSelection(value: $scrubNetWorthIndex)
                .onChange(of: activeIdx) { oldVal, newVal in
                    if newVal != nil && newVal != oldVal && !reduceMotion { Haptics.selection() }
                }
                .padding(.trailing, 8)
                .frame(height: 155)
            }
        }
    }

    // MARK: - Top Budget Alerts

    private func budgetAlertCard(overview: BudgetOverview) -> some View {
        let remainder = overview.remaining
        let year = appState.selectedMonth == 0
        return LedgerCard {
            VStack(alignment: .leading, spacing: 12) {
                rowLayout {
                    Text(year ? "年度预算" : "月度预算").font(.headline)
                    if typeSize < .xxLarge { Spacer(minLength: 4) }
                    Button {
                        Haptics.selection()
                        appState.selectedTab = .budget
                    } label: {
                        CardHeaderActionLabel(overview.totalBudget > 0 ? "查看预算" : "设置预算", color: accent)
                    }
                    .buttonStyle(.plain)
                }
                if overview.totalBudget > 0 {
                    rowLayout {
                        overviewFigure(remainder < 0 ? "已超出" : "还可用", abs(remainder),
                                       color: remainder < 0 ? AppTheme.expenseColor : Color.primary)
                        overviewFigure("总预算", overview.totalBudget, color: .secondary)
                    }
                    ProgressView(value: min(1, max(0, overview.ratio)))
                        .tint(remainder < 0 ? AppTheme.expenseColor : accent)
                        .accessibilityLabel("预算使用进度")
                    Text("净支出 " + appState.money(overview.totalSpent) + " · " + String(format: "%.0f%%", overview.ratio * 100))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    if let daily = overview.dailyAllowance, let days = overview.daysRemaining, remainder >= 0 {
                        Text("含今天还剩 \(days) 天，日均可用 \(appState.money(daily))")
                            .font(.subheadline)
                    }
                } else {
                    Text("设定预算后，这里会显示剩余额度和分类进度。").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(overview.items.filter { $0.budget > 0 && $0.ratio >= 0.8 }.prefix(2)) { item in
                    Button {
                        appState.jumpToLedger(category: item.name, type: .expense)
                        appState.ledgerFilter.throughDate = appState.today
                    } label: {
                        HStack(spacing: 6) {
                            LabeledContent(item.name, value: item.isOver ? "超出 " + appState.money(item.spent - item.budget) : "已用 \(item.percent)%")
                                .monospacedDigit()
                                .foregroundStyle(item.isOver ? AppTheme.expenseColor : Color.primary)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Recent Transactions

    private func recentTransactionsCard(rows: [Transaction]) -> some View {
        LedgerCard {
            VStack(alignment: .leading, spacing: 10) {
                rowLayout {
                    Text("最近流水").font(.headline)
                    if typeSize < .xxLarge { Spacer(minLength: 4) }
                    Button {
                        Haptics.selection()
                        appState.jumpToLedger()
                    } label: {
                        CardHeaderActionLabel("全部明细", color: accent)
                    }
                    .buttonStyle(.plain)
                }

                if rows.isEmpty {
                    Text("所选期间暂无已到日期的记录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 10)
                } else {
                    ForEach(rows) { tx in
                        let acc = appState.document.account(by: tx.accountId)
                        let toAcc = tx.toAccountId.flatMap { appState.document.account(by: $0) }
                        Button {
                            Haptics.light()
                            impact = tx
                        } label: {
                            TransactionRowView(
                                transaction: tx,
                                accountName: acc?.name ?? "未知账户",
                                toAccountName: toAcc?.name,
                                accountTint: acc?.tint ?? "#8e8e93",
                                hideAmounts: appState.hideAmounts,
                                customStyles: appState.document.categoryStyles
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if tx.id != rows.last?.id { Divider() }
                    }
                }
            }
        }
    }

    private func shortAxis(_ value: Double) -> String {
        if appState.hideAmounts { return "••" }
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

// MARK: - Home Module Reorder & Visibility Editor Sheet

public struct HomeLayoutEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public var body: some View {
        let accent = appState.accentColor(for: colorScheme)
        NavigationStack {
            List {
                Section {
                    ForEach(appState.homeModuleOrder) { module in
                        let isVisible = !appState.hiddenHomeModules.contains(module)
                        Toggle(isOn: Binding(
                            get: { isVisible },
                            set: { _ in appState.toggleHomeModule(module) }
                        )) {
                            HStack(spacing: 12) {
                                Image(systemName: module.systemImage)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(isVisible ? accent : .secondary)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(module.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(isVisible ? .primary : .secondary)
                                    Text(module.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onMove { source, destination in
                        appState.moveHomeModules(from: source, to: destination)
                    }
                } header: {
                    Text("按住右侧 ≡ 拖动调整总览板块顺序")
                } footer: {
                    Text("打开需要的板块，至少保留一个。在总览长按卡片也能调整。")
                }

                Section {
                    Button("恢复默认排列与显示") {
                        appState.resetHomeLayout()
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("自定义总览板块")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .ledgerToastOverlay()
    }
}


// Only build series that can actually appear, including when privacy mode is enabled.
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
        let scoped = state.ledgerCache.overviewLedger(doc, year: year, month: month)
        let period = LedgerCalculator.periodSummary(year: year, month: month, in: scoped, asOf: today)
        summary = period
        flow = financial.contains(.allocationFlow) ? state.incomeTree : nil
        loans = financial.contains(.loans) ? LoanOverviewSnapshot(doc: doc, plan: state.planResult, today: today) : nil
        let last = LedgerCalculator.chartEnd(year: year, month: 0, today: today)
        let end = LedgerCalculator.chartEnd(year: year, month: month, today: today)
        monthly = financial.contains(.trendChart) && last > 0
            ? Array(state.ledgerCache.monthlySeries(doc, year: year, today: today).prefix(last)) : []
        netWorth = financial.contains(.netWorth) && end > 0 && !doc.accounts.isEmpty
            ? LedgerCalculator.netWorthSeries(endingYear: year, endingMonth: end, in: doc, asOf: today) : []
        budget = financial.contains(.budgetAlert)
            ? LedgerCalculator.budgetOverview(year: year, month: month, in: scoped, now: LedgerDate.date(from: today) ?? Date(), asOf: today) : nil
        let latest = show.contains(.recentTx)
            ? LedgerCalculator.dashboardRecent(in: scoped, year: year, month: month, today: today) : []
        if latest.contains(where: { $0.reimburseStatus != nil || $0.reimbursedAmount != nil }) {
            let credits = state.cachedSettlement.credits
            recent = latest.map { credits.display($0) }
        } else {
            recent = latest
        }
        let current = year == LedgerDate.year(of: today) && month == LedgerDate.month(of: today)
        isCurrentMonth = current
        agenda = show.contains(.agenda) && current
            ? (state.planResult?.scheduled ?? []).filter { $0.isOverdue || $0.effectiveMonth == LedgerDate.yearMonth(of: today) } : []
        posted = show.contains(.agenda) && !current
            ? period.countedTransactions.filter { $0.fixedRule != nil || $0.paymentKey != nil } : []
        stats = financial.isDisjoint(with: [.pace, .bigExpenses, .reimbursements]) ? nil
            : DashboardMetrics(summary: period, today: today, ledger: doc)
    }
}

private struct BillPreview: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    let bill: PlanResult.Bill
    var body: some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            HStack(spacing: 10) {
                Image(systemName: bill.isOverdue ? "exclamationmark.circle" : "calendar")
                    .foregroundStyle(bill.isOverdue ? AppTheme.expenseColor : state.accentColor(for: colorScheme))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(bill.title).font(.subheadline.weight(.medium))
                    Text(bill.date + " · " + bill.sourceLabel + (bill.affectsReserve ? " · 已预留" : "") + (bill.isOverdue ? " · 逾期" : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if typeSize < .xxLarge { Spacer(minLength: 4) }
            HStack(spacing: 6) {
                Text(state.cash(bill.cents)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    .accessibilityLabel(state.hideAmounts ? "金额已隐藏" : state.cash(bill.cents))
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct BillAgendaList: View {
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
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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
        .sheet(item: $active) { bill in BillCheckSheet(bill: bill, confirmedRule: nil) }
        .sheet(item: $done) { entry in
            BillCheckSheet(bill: nil, confirmedRule: (rule: entry.rule, month: entry.month, tx: entry.transaction))
        }
        .sheet(item: $activeLoanEntry) { entry in
            BillCheckSheet(bill: nil, confirmedRule: nil, loanTarget: (entry.loan.id, entry.item.id))
        }
    }
}



