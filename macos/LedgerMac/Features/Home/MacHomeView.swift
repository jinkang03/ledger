import Charts
import SwiftUI

private enum MacTrendStyle: String, CaseIterable {
    case line = "折线"
    case bar = "柱状"
}

private enum MacHomeLayoutRow: Identifiable {
    case single(HomeModuleID)
    case pair(HomeModuleID, HomeModuleID)

    var id: String {
        switch self {
        case .single(let a): return "s-\(a.rawValue)"
        case .pair(let a, let b): return "p-\(a.rawValue)-\(b.rawValue)"
        }
    }
}

public struct MacHomeView: View {
    @Environment(MacAppState.self) private var appState
    @State private var scrubX: Double? = nil
    @State private var trendStyle: MacTrendStyle = .line
    @State private var scrubNetWorthLabel: String? = nil
    @State private var selectedExpenseSlice: String? = nil
    @State private var selectedIncomeSlice: String? = nil

    public init() {}

    private func buildLayoutRows(from modules: [HomeModuleID], hasNetWorth: Bool) -> [MacHomeLayoutRow] {
        let active = modules.filter { m in
            if m == .netWorth && !hasNetWorth { return false }
            return true
        }
        var rows: [MacHomeLayoutRow] = []
        var pendingCompact: HomeModuleID? = nil

        for module in active {
            let isFullWidth = (module == .breakdown || module == .netWorth)
            if isFullWidth {
                if let p = pendingCompact {
                    rows.append(.single(p))
                    pendingCompact = nil
                }
                rows.append(.single(module))
            } else {
                if let p = pendingCompact {
                    rows.append(.pair(p, module))
                    pendingCompact = nil
                } else {
                    pendingCompact = module
                }
            }
        }
        if let p = pendingCompact {
            rows.append(.single(p))
        }
        return rows
    }

    public var body: some View {
        let summary = LedgerCalculator.periodSummary(year: appState.selectedYear, month: appState.selectedMonth, in: appState.document)
        let monthly = LedgerCalculator.monthlySeries(year: appState.selectedYear, in: appState.document)
        let nwSeries = LedgerCalculator.netWorthSeries(endingYear: appState.selectedYear, endingMonth: appState.selectedMonth, months: 12, in: appState.document)
        let budget = LedgerCalculator.budgetOverview(year: appState.selectedYear, month: appState.selectedMonth, in: appState.document)
        let pendingRules = LedgerCalculator.pendingRecurringRules(in: appState.document)
        let isCompletelyEmpty = appState.document.transactions.isEmpty && appState.document.accounts.isEmpty
        let hasNetWorth = !isCompletelyEmpty
        let visibleModules = appState.homeModuleOrder.filter { !appState.hiddenHomeModules.contains($0) }
        let layoutRows = buildLayoutRows(from: visibleModules, hasNetWorth: hasNetWorth)

        let twoCol = [GridItem(.adaptive(minimum: 380), spacing: 18, alignment: .top)]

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

                if !pendingRules.isEmpty {
                    pendingRecurringBar(rules: pendingRules)
                }

                // Dynamically ordered user-customizable Bento layout
                ForEach(layoutRows) { row in
                    switch row {
                    case .single(let module):
                        moduleContent(
                            module,
                            twoCol: twoCol,
                            summary: summary,
                            monthly: monthly,
                            nwSeries: nwSeries,
                            budget: budget
                        )
                    case .pair(let first, let second):
                        LazyVGrid(columns: twoCol, spacing: 18) {
                            moduleContent(first, twoCol: twoCol, summary: summary, monthly: monthly, nwSeries: nwSeries, budget: budget)
                            moduleContent(second, twoCol: twoCol, summary: summary, monthly: monthly, nwSeries: nwSeries, budget: budget)
                        }
                    }
                }
            }
            .padding(24)
            .padding(.bottom, 32)
        }
        .onChange(of: appState.selectedYear) { _, _ in selectedExpenseSlice = nil; selectedIncomeSlice = nil }
        .onChange(of: appState.selectedMonth) { _, _ in selectedExpenseSlice = nil; selectedIncomeSlice = nil }
    }

    @ViewBuilder
    private func moduleContent(
        _ module: HomeModuleID,
        twoCol: [GridItem],
        summary: PeriodSummary,
        monthly: [MonthlyPoint],
        nwSeries: [NetWorthPoint],
        budget: BudgetOverview
    ) -> some View {
        Group {
            switch module {
            case .heroBalance:
                heroSummaryCard(summary: summary)
            case .trendChart:
                trendChartCard(series: monthly)
            case .breakdown:
                LazyVGrid(columns: twoCol, spacing: 18) {
                    breakdownCard(title: "支出构成", rows: summary.countedTransactions, type: .expense, selection: $selectedExpenseSlice)
                    breakdownCard(title: "收入构成", rows: summary.countedTransactions, type: .income, selection: $selectedIncomeSlice)
                }
            case .netWorth:
                netWorthChartCard(series: nwSeries)
            case .budgetAlert:
                budgetAlertCard(overview: budget)
            case .recentTx:
                recentTransactionsCard(rows: Array(summary.countedTransactions.prefix(6)))
            }
        }
        .contextMenu {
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
    }

    private func pendingRecurringBar(rules: [RecurringRule]) -> some View {
        MacCard(padding: 16, moodTint: Color.accentColor) {
            VStack(alignment: .leading, spacing: 10) {
                Label("本月待确认固定账单（\(rules.count) 项）", systemImage: "calendar.badge.clock")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)

                ForEach(rules) { rule in
                    HStack {
                        Text(rule.title).font(.subheadline.weight(.semibold))
                        Text("每月 \(rule.dayOfMonth) 日 · \(rule.category) · \(MoneyMath.format(rule.amount, hidden: appState.hideAmounts))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("本月跳过") { appState.skipRecurringRule(rule) }
                            .adaptiveSecondaryButtonStyle()
                        Button("确认入账") { appState.confirmRecurringRule(rule) }
                            .adaptivePrimaryButtonStyle()
                    }
                }
            }
        }
    }

    private func heroSummaryCard(summary: PeriodSummary) -> some View {
        let isOver = summary.balance < 0
        let deltaPrefix = summary.month == 0 ? "同比" : "环比"
        let rate = summary.savingsRate ?? 0
        let rateProgress = max(0, min(rate / 100.0, 1.0))
        let moodColor: Color = isOver
            ? AppTheme.expenseColor
            : (summary.income > 0 && rate < 20 ? AppTheme.warningColor : AppTheme.incomeColor)

        return MacCard(padding: 20, moodTint: summary.transactionCount > 0 ? moodColor : Color.accentColor) {
            VStack(alignment: .leading, spacing: 16) {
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
                            size: 38,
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
                            Text(summary.savingsRate.map { String(format: "%.0f%%", $0) } ?? "—")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        .frame(width: 60, height: 60)
                        Text("储蓄率").font(.caption2).foregroundStyle(.secondary)
                    }
                }

                Divider()

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("收入").font(.caption).foregroundStyle(.secondary)
                        MoneyText(summary.income, hidden: appState.hideAmounts, size: 20, weight: .semibold, color: AppTheme.incomeColor)
                        if let d = summary.incomeDelta { DeltaBadge(d) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("支出").font(.caption).foregroundStyle(.secondary)
                        MoneyText(summary.expense, hidden: appState.hideAmounts, size: 20, weight: .semibold, color: AppTheme.expenseColor)
                        if let d = summary.expenseDelta { DeltaBadge(d) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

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
                                .foregroundStyle(Color.accentColor)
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
                    .pickerStyle(.segmented)
                    .frame(width: 112)
                }

                Chart {
                    if trendStyle == .line {
                        ForEach(series) { point in
                            let xPos = Double(point.month)
                            AreaMark(x: .value("月份", xPos), y: .value("收入", point.income), series: .value("类型", "收入"))
                                .foregroundStyle(LinearGradient(colors: [AppTheme.incomeColor.opacity(0.18), AppTheme.incomeColor.opacity(0.01)], startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.catmullRom)
                            LineMark(x: .value("月份", xPos), y: .value("收入", point.income), series: .value("类型", "收入"))
                                .foregroundStyle(AppTheme.incomeColor)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .interpolationMethod(.catmullRom)
                            LineMark(x: .value("月份", xPos), y: .value("支出", point.expense), series: .value("类型", "支出"))
                                .foregroundStyle(AppTheme.expenseColor)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .interpolationMethod(.catmullRom)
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
                            if point.expense > 0 {
                                BarMark(
                                    x: .value("月份", Double(point.month) + 0.17),
                                    y: .value("支出", point.expense),
                                    width: .fixed(10)
                                )
                                .foregroundStyle(AppTheme.expenseColor.opacity(isHL ? 1.0 : 0.45))
                                .cornerRadius(4)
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
                        Button("查看明细 →") {
                            appState.jumpToLedger(category: f.name, type: type == .income ? .income : .expense)
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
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
                                .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Color.accentColor)
                        } else {
                            Text("区间累计变化 \(MoneyMath.format(growth, signed: true, hidden: appState.hideAmounts))")
                                .font(.caption.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(growth >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor)
                        }
                    }
                    Spacer()
                    MoneyText(active?.netWorth ?? latest, hidden: appState.hideAmounts, size: 20, weight: .bold, color: Color.accentColor)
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
                            .foregroundStyle(Color.accentColor).symbolSize(54)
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
                HStack {
                    Text("预算进度").font(.headline)
                    Spacer()
                    if let daily = overview.dailyAllowance, let days = overview.daysRemaining {
                        Text("余\(days)天 · 日均 \(MoneyMath.format(daily, hidden: appState.hideAmounts))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Button("管理") { appState.selectedSection = .budget }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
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
                    Button("全部明细") { appState.jumpToLedger() }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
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

                        Image(systemName: module.systemImage)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(isVisible ? Color.accentColor : .secondary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(module.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isVisible ? .primary : .secondary)
                            Text(module.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        HStack(spacing: 4) {
                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    appState.moveHomeModule(module, by: -1)
                                }
                            } label: {
                                Image(systemName: "chevron.up")
                                    .frame(width: 22, height: 22)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(index == 0)
                            .help("上移")

                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    appState.moveHomeModule(module, by: 1)
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                                    .frame(width: 22, height: 22)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(index == appState.homeModuleOrder.count - 1)
                            .help("下移")
                        }

                        Toggle("", isOn: Binding(
                            get: { isVisible },
                            set: { _ in appState.toggleHomeModule(module) }
                        ))
                        .labelsHidden()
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
        .frame(width: 540, height: 420)
    }
}
