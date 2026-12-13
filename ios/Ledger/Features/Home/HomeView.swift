import SwiftUI
import Charts

private enum TrendChartStyle: String, CaseIterable {
    case line = "折线"
    case bar = "柱状"
}

public struct HomeView: View {
    @Environment(AppState.self) private var appState
    @State private var scrubX: Double? = nil
    @State private var trendStyle: TrendChartStyle = .line
    @State private var scrubNetWorthLabel: String? = nil
    @State private var breakdownType: TransactionType = .expense
    @State private var selectedSliceName: String? = nil

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let summary = LedgerCalculator.periodSummary(year: state.selectedYear, month: state.selectedMonth, in: state.document)
        let monthly = LedgerCalculator.monthlySeries(year: state.selectedYear, in: state.document)
        let netWorthSeries = LedgerCalculator.netWorthSeries(endingYear: state.selectedYear, endingMonth: state.selectedMonth, months: 12, in: state.document)
        let budget = LedgerCalculator.budgetOverview(year: state.selectedYear, month: state.selectedMonth, in: state.document)
        let pendingRules = LedgerCalculator.pendingRecurringRules(in: state.document)
        let years = Array(Set(LedgerCalculator.availableYears(in: state.document) + [state.selectedYear])).sorted(by: >)
        let isCompletelyEmpty = state.document.transactions.isEmpty && state.document.accounts.isEmpty
        let visibleModules = state.homeModuleOrder.filter { !state.hiddenHomeModules.contains($0) }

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
                            state.syncPeriodToFilter()
                        }
                        .onChange(of: state.selectedMonth) { _, _ in
                            selectedSliceName = nil
                            state.syncPeriodToFilter()
                        }

                        if isCompletelyEmpty {
                            EmptyLedgerOnboardingCard(
                                onImportFile: { state.showFileImporter = true },
                                onAddAccount: { state.activeSheet = .accountEditor(nil) },
                                onQuickRecord: { state.activeSheet = .quickEntry(editing: nil, initialType: nil) }
                            )
                        }

                        if !pendingRules.isEmpty {
                            pendingRecurringCard(rules: pendingRules)
                        }

                        // Dynamically ordered user-customizable modules
                        ForEach(visibleModules) { module in
                            moduleView(
                                module,
                                summary: summary,
                                monthly: monthly,
                                netWorthSeries: netWorthSeries,
                                budget: budget
                            )
                            .contextMenu {
                                Button {
                                    Haptics.light()
                                    state.activeSheet = .homeLayout
                                } label: {
                                    Label("自定义总览板块顺序…", systemImage: "arrow.up.arrow.down")
                                }
                                Button {
                                    Haptics.light()
                                    state.activeSheet = .themeStudio
                                } label: {
                                    Label("切换软件主题…", systemImage: "paintpalette.fill")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 128)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("总览")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        state.activeSheet = .homeLayout
                    } label: {
                        Image(systemName: "square.grid.2x2")
                    }
                    .accessibilityLabel("调整总览板块顺序")

                    Button {
                        Haptics.selection()
                        state.hideAmounts.toggle()
                    } label: {
                        Image(systemName: state.hideAmounts ? "eye.slash.fill" : "eye.fill")
                    }
                    .accessibilityLabel(state.hideAmounts ? "显示金额" : "隐藏金额")

                    Button {
                        Haptics.light()
                        state.activeSheet = .settings
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                    .accessibilityLabel("设置")
                }
            }
        }
    }

    @ViewBuilder
    private func moduleView(
        _ module: HomeModuleID,
        summary: PeriodSummary,
        monthly: [MonthlyPoint],
        netWorthSeries: [NetWorthPoint],
        budget: BudgetOverview
    ) -> some View {
        switch module {
        case .heroBalance:
            heroBalanceCard(summary: summary)
                .simultaneousGesture(monthSwipeGesture)
        case .trendChart:
            trendChartCard(series: monthly)
        case .breakdown:
            breakdownCard(rows: summary.countedTransactions)
        case .netWorth:
            if !appState.document.transactions.isEmpty || !appState.document.accounts.isEmpty {
                netWorthChartCard(series: netWorthSeries)
            }
        case .budgetAlert:
            if !budget.items.isEmpty || budget.totalBudget > 0 {
                budgetAlertCard(overview: budget)
            }
        case .recentTx:
            recentTransactionsCard(rows: Array(summary.countedTransactions.prefix(5)))
        }
    }

    // MARK: - Month Swipe Gesture

    private var monthSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 44, coordinateSpace: .local)
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) * 1.6 else { return }
                Haptics.selection()
                let delta = value.translation.width < 0 ? 1 : -1
                if appState.selectedMonth == 0 {
                    appState.selectedYear += delta
                } else {
                    let total = appState.selectedYear * 12 + (appState.selectedMonth - 1) + delta
                    appState.selectedYear = total / 12
                    appState.selectedMonth = (total % 12) + 1
                    if appState.selectedMonth <= 0 {
                        appState.selectedYear -= 1
                        appState.selectedMonth += 12
                    }
                }
                appState.syncPeriodToFilter()
            }
    }

    // MARK: - Pending Recurring Bills

    private func pendingRecurringCard(rules: [RecurringRule]) -> some View {
        LedgerCard(padding: 16, moodTint: Color.accentColor) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("本月待确认固定账单", systemImage: "calendar.badge.clock")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Text("\(rules.count) 项")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                ForEach(rules) { rule in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.title).font(.subheadline.weight(.semibold))
                            Text("每月 \(rule.dayOfMonth) 日 · \(rule.category) · \(MoneyMath.format(rule.amount, hidden: appState.hideAmounts))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("跳过") { appState.skipRecurringRule(rule) }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)

                        Button("入账") { appState.confirmRecurringRule(rule) }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.glassProminent)
                    }
                }
            }
        }
    }

    // MARK: - Hero Balance Card (Emotional Mood Aura)

    private func heroBalanceCard(summary: PeriodSummary) -> some View {
        let isOver = summary.balance < 0
        let deltaPrefix = summary.month == 0 ? "同比" : "环比"
        let rate = summary.savingsRate ?? 0
        let rateProgress = max(0, min(rate / 100.0, 1.0))
        let moodColor: Color = isOver
            ? AppTheme.expenseColor
            : (summary.income > 0 && rate < 20 ? AppTheme.warningColor : AppTheme.incomeColor)

        return LedgerCard(padding: 20, moodTint: summary.transactionCount > 0 ? moodColor : Color.accentColor) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(isOver ? "本期超支" : "本期结余")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            if appState.document.settings.hidePing {
                                Text("已排除平账")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.12), in: Capsule())
                            }
                        }

                        MoneyText(
                            abs(summary.balance),
                            hidden: appState.hideAmounts,
                            size: 40,
                            weight: .bold,
                            color: isOver ? AppTheme.expenseColor : AppTheme.incomeColor
                        )

                        HStack(spacing: 8) {
                            if let delta = summary.balanceDelta { DeltaBadge(delta, prefix: deltaPrefix) }
                            Text("\(summary.transactionCount) 笔统计流水")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    VStack(spacing: 4) {
                        ZStack {
                            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 6.5)
                            Circle()
                                .trim(from: 0, to: rateProgress)
                                .stroke(
                                    LinearGradient(colors: [moodColor, moodColor.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                    style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: rateProgress)

                            Text(summary.savingsRate.map { String(format: "%.0f%%", $0) } ?? "—")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        .frame(width: 60, height: 60)
                        Text("储蓄率").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                    }
                }

                Divider()

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("收入").font(.caption).foregroundStyle(.secondary)
                        MoneyText(summary.income, hidden: appState.hideAmounts, size: 21, weight: .semibold, color: AppTheme.incomeColor)
                        if let incDelta = summary.incomeDelta { DeltaBadge(incDelta) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("支出").font(.caption).foregroundStyle(.secondary)
                        MoneyText(summary.expense, hidden: appState.hideAmounts, size: 21, weight: .semibold, color: AppTheme.expenseColor)
                        if let expDelta = summary.expenseDelta { DeltaBadge(expDelta) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Interactive Monthly Trend (Fixed Side-by-Side Bar + Line Chart)

    private func trendChartCard(series: [MonthlyPoint]) -> some View {
        let activeMonth: Int? = scrubX.map { min(12, max(1, Int($0.rounded()))) }
        let activePoint = activeMonth.flatMap { m in series.first(where: { $0.month == m }) }
        let highlightMonth = activeMonth ?? (appState.selectedMonth > 0 ? appState.selectedMonth : nil)

        return LedgerCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(String(appState.selectedYear))年收支趋势")
                            .font(.headline)
                        if let p = activePoint {
                            Text("\(p.month)月  收 \(MoneyMath.format(p.income, hidden: appState.hideAmounts)) · 支 \(MoneyMath.format(p.expense, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.accentColor)
                        } else {
                            HStack(spacing: 10) {
                                Label("收入", systemImage: "circle.fill").font(.caption2).foregroundStyle(AppTheme.incomeColor)
                                Label("支出", systemImage: "circle.fill").font(.caption2).foregroundStyle(AppTheme.expenseColor)
                            }
                        }
                    }
                    Spacer()
                    Picker("图表形态", selection: $trendStyle) {
                        ForEach(TrendChartStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 108)
                }

                Chart {
                    if trendStyle == .line {
                        ForEach(series) { point in
                            let xPos = Double(point.month)
                            AreaMark(
                                x: .value("月份", xPos),
                                y: .value("收入", point.income),
                                series: .value("类型", "收入")
                            )
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [AppTheme.incomeColor.opacity(0.20), AppTheme.incomeColor.opacity(0.01)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .interpolationMethod(.catmullRom)

                            LineMark(
                                x: .value("月份", xPos),
                                y: .value("收入", point.income),
                                series: .value("类型", "收入")
                            )
                            .foregroundStyle(AppTheme.incomeColor)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .interpolationMethod(.catmullRom)

                            LineMark(
                                x: .value("月份", xPos),
                                y: .value("支出", point.expense),
                                series: .value("类型", "支出")
                            )
                            .foregroundStyle(AppTheme.expenseColor)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .interpolationMethod(.catmullRom)

                            if point.month == highlightMonth {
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
                            if point.expense > 0 {
                                BarMark(
                                    x: .value("月份", Double(point.month) + 0.17),
                                    y: .value("支出", point.expense),
                                    width: .fixed(7)
                                )
                                .foregroundStyle(AppTheme.expenseColor.opacity(isHL ? 1.0 : 0.45))
                                .cornerRadius(3.5)
                            }
                        }
                    }

                    if let m = highlightMonth {
                        RuleMark(x: .value("选中月份", Double(m)))
                            .foregroundStyle(Color.accentColor.opacity(0.25))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    }
                }
                .chartXScale(domain: 0.4...12.6)
                .chartXAxis {
                    AxisMarks(values: [1.0, 3.0, 5.0, 7.0, 9.0, 11.0, 12.0]) { value in
                        AxisValueLabel {
                            if let m = value.as(Double.self) { Text("\(Int(m))月").font(.caption2) }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                            .foregroundStyle(Color.primary.opacity(0.1))
                        AxisValueLabel {
                            if let v = value.as(Double.self) { Text(shortAxis(v)).font(.caption2).monospacedDigit() }
                        }
                    }
                }
                .chartXSelection(value: $scrubX)
                .onChange(of: activeMonth) { oldVal, newVal in
                    if newVal != nil && newVal != oldVal { Haptics.selection() }
                }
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
                HStack {
                    Text(breakdownType == .expense ? "支出构成" : "收入构成").font(.headline)
                    Spacer()
                    Picker("构成类型", selection: $breakdownType) {
                        Text("支出").tag(TransactionType.expense)
                        Text("收入").tag(TransactionType.income)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 132)
                    .onChange(of: breakdownType) { _, _ in selectedSliceName = nil }
                }

                if slices.isEmpty {
                    Text("当前周期没有\(breakdownType.title)记录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 20)
                } else {
                    HStack(alignment: .center, spacing: 16) {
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
                                .foregroundStyle(vis.color.opacity(dim ? 0.30 : 1.0))
                            }
                            .frame(width: 136, height: 136)
                            .animation(.spring(response: 0.32, dampingFraction: 0.78), value: selectedSliceName)

                            VStack(spacing: 2) {
                                Text(focusedSlice?.name ?? (breakdownType == .expense ? "总支出" : "总收入"))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text(MoneyMath.format(focusedSlice?.amount ?? grandTotal, hidden: appState.hideAmounts))
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .minimumScaleFactor(0.7)
                                    .lineLimit(1)
                                if let f = focusedSlice {
                                    Text("\(Int((f.share * 100).rounded()))% · \(f.count)笔")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 78)
                        }

                        VStack(spacing: 8) {
                            ForEach(slices.prefix(5)) { slice in
                                let vis = CategoryVisuals.resolve(category: slice.name, type: breakdownType, customStyles: appState.document.categoryStyles)
                                let isFocused = focusedSlice?.name == slice.name
                                Button {
                                    Haptics.selection()
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                        selectedSliceName = isFocused ? nil : slice.name
                                    }
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: vis.icon)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(vis.color)
                                            .frame(width: 18)
                                        Text(slice.name)
                                            .font(.subheadline.weight(isFocused ? .bold : .regular))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(MoneyMath.format(slice.amount, hidden: appState.hideAmounts))
                                            .font(.subheadline.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(.primary)
                                        Text("\(Int((slice.share * 100).rounded()))%")
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                            .frame(width: 32, alignment: .trailing)
                                    }
                                    .padding(.vertical, 3)
                                    .padding(.horizontal, 6)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isFocused ? vis.color.opacity(0.14) : Color.clear))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if let focused = focusedSlice {
                        HStack {
                            Text("已选中「\(focused.name)」(\(focused.count) 笔)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                Haptics.selection()
                                appState.jumpToLedger(category: focused.name, type: breakdownType == .income ? .income : .expense)
                            } label: {
                                HStack(spacing: 4) {
                                    Text("查看该分类明细")
                                    Image(systemName: "arrow.right")
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
    }

    // MARK: - Net Worth Growth Curve

    private func netWorthChartCard(series: [NetWorthPoint]) -> some View {
        let active = scrubNetWorthLabel.flatMap { lbl in series.first(where: { $0.label == lbl }) }
        let latest = series.last?.netWorth ?? 0
        let first = series.first?.netWorth ?? 0
        let growth = MoneyMath.round2(latest - first)

        return LedgerCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("净资产走势（近 12 个月）").font(.headline)
                        if let p = active {
                            Text("\(String(p.year))年\(p.month)月末  净资产 \(MoneyMath.format(p.netWorth, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.accentColor)
                        } else {
                            Text("区间变化 \(MoneyMath.format(growth, signed: true, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(growth >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor)
                        }
                    }
                    Spacer()
                    MoneyText(active?.netWorth ?? latest, hidden: appState.hideAmounts, size: 17, weight: .bold, color: Color.accentColor)
                }

                Chart(series) { point in
                    AreaMark(x: .value("月份", point.label), y: .value("净资产", point.netWorth))
                        .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.28), Color.accentColor.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.catmullRom)
                    LineMark(x: .value("月份", point.label), y: .value("净资产", point.netWorth))
                        .foregroundStyle(Color.accentColor)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.catmullRom)
                    if let active, active.id == point.id {
                        PointMark(x: .value("月份", point.label), y: .value("净资产", point.netWorth))
                            .foregroundStyle(Color.accentColor)
                            .symbolSize(52)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 6)) { value in
                        AxisValueLabel { if let s = value.as(String.self) { Text(s).font(.caption2) } }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3])).foregroundStyle(Color.primary.opacity(0.1))
                        AxisValueLabel { if let v = value.as(Double.self) { Text(shortAxis(v)).font(.caption2).monospacedDigit() } }
                    }
                }
                .chartXSelection(value: $scrubNetWorthLabel)
                .onChange(of: scrubNetWorthLabel) { oldVal, newVal in
                    if newVal != nil && newVal != oldVal { Haptics.selection() }
                }
                .frame(height: 150)
            }
        }
    }

    // MARK: - Top Budget Alerts

    private func budgetAlertCard(overview: BudgetOverview) -> some View {
        LedgerCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("预算进度").font(.headline)
                    Spacer()
                    if let daily = overview.dailyAllowance, let days = overview.daysRemaining {
                        Text("余\(days)天 · 日均 \(MoneyMath.format(daily, hidden: appState.hideAmounts))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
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
                                    .fill(isOverTotal ? AppTheme.expenseColor : (overview.ratio >= 0.8 ? AppTheme.warningColor : Color.accentColor))
                                    .frame(width: geo.size.width * min(max(overview.ratio, 0), 1))
                            }
                        }
                        .frame(height: 7)
                    }
                    if !overview.items.isEmpty {
                        Divider()
                    }
                }

                ForEach(overview.items.prefix(3)) { item in
                    let vis = CategoryVisuals.resolve(category: item.name, type: .expense, customStyles: appState.document.categoryStyles)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Image(systemName: vis.icon).font(.caption.weight(.semibold)).foregroundStyle(vis.color)
                            Text(item.name).font(.subheadline.weight(.medium))
                            Spacer()
                            Text(item.budget > 0
                                 ? "\(item.percent)% · \(MoneyMath.format(item.spent, hidden: appState.hideAmounts)) / \(MoneyMath.format(item.budget, hidden: appState.hideAmounts))"
                                 : "\(MoneyMath.format(item.spent, hidden: appState.hideAmounts)) · 未设预算")
                                .font(.caption)
                                .monospacedDigit()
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

                Button {
                    Haptics.selection()
                    appState.selectedTab = .budget
                } label: {
                    HStack {
                        Text("查看全部预算")
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                }
                .padding(.top, 2)
            }
        }
    }

    // MARK: - Recent Transactions

    private func recentTransactionsCard(rows: [Transaction]) -> some View {
        LedgerCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("最近流水").font(.headline)
                    Spacer()
                    Button("全部明细") {
                        Haptics.selection()
                        appState.jumpToLedger()
                    }
                    .font(.subheadline.weight(.semibold))
                }

                if rows.isEmpty {
                    Text("当前周期暂无记账记录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 10)
                } else {
                    ForEach(rows) { tx in
                        let acc = appState.document.account(by: tx.accountId)
                        let toAcc = tx.toAccountId.flatMap { appState.document.account(by: $0) }
                        Button {
                            Haptics.light()
                            appState.activeSheet = .quickEntry(editing: tx, initialType: nil)
                        } label: {
                            TransactionRowView(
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

// MARK: - Home Module Reorder & Visibility Editor Sheet

public struct HomeLayoutEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(appState.homeModuleOrder) { module in
                        let isVisible = !appState.hiddenHomeModules.contains(module)
                        HStack(spacing: 12) {
                            Image(systemName: module.systemImage)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(isVisible ? Color.accentColor : .secondary)
                                .frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(module.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isVisible ? .primary : .secondary)
                                Text(module.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { isVisible },
                                set: { _ in appState.toggleHomeModule(module) }
                            ))
                            .labelsHidden()
                        }
                    }
                    .onMove { source, destination in
                        appState.moveHomeModules(from: source, to: destination)
                    }
                } header: {
                    Text("按住右侧 ≡ 拖动调整总览板块顺序")
                } footer: {
                    Text("也可以开关右侧滑块隐藏不需要的板块；在总览页长按任意卡片也能随时打开这里。")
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
    }
}
