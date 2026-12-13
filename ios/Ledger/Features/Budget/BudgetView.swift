import SwiftUI

public struct BudgetView: View {
    @Environment(AppState.self) private var appState
    @State private var editingCategory: CategoryBudgetItem?
    @State private var budgetInput: String = ""
    @State private var showTotalBudgetEditor = false
    @State private var totalBudgetInput: String = ""

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let years = LedgerCalculator.availableYears(in: state.document)
        let overview = LedgerCalculator.budgetOverview(year: state.selectedYear, month: state.selectedMonth, in: state.document)
        let period = LedgerCalculator.periodSummary(year: state.selectedYear, month: state.selectedMonth, in: state.document)
        let expenseRanks = LedgerCalculator.categoryBreakdown(rows: period.countedTransactions, type: .expense)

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
                        .onChange(of: state.selectedYear) { _, _ in state.syncPeriodToFilter() }
                        .onChange(of: state.selectedMonth) { _, _ in state.syncPeriodToFilter() }

                        totalBudgetHeroCard(overview: overview)

                        categoryBudgetsCard(overview: overview)

                        expenseRankingCard(ranks: expenseRanks)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 110)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("预算")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        state.activeSheet = .settings
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("分类与预算设置")
                }
            }
            .sheet(item: $editingCategory) { item in
                budgetAdjustSheet(for: item)
            }
            .sheet(isPresented: $showTotalBudgetEditor) {
                totalBudgetAdjustSheet
            }
        }
    }

    private func totalBudgetHeroCard(overview: BudgetOverview) -> some View {
        let isOver = overview.remaining < 0 && overview.totalBudget > 0
        let scope = appState.selectedMonth == 0 ? "全年" : "本月"

        return LedgerCard(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text("\(scope)剩余可用预算")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(overview.usesCustomTotalBudget ? "月度总预算" : "按分类汇总")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(overview.usesCustomTotalBudget ? Color.accentColor : .secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    (overview.usesCustomTotalBudget ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.12)),
                                    in: Capsule()
                                )
                        }
                        MoneyText(
                            overview.totalBudget > 0 ? overview.remaining : -overview.totalSpent,
                            hidden: appState.hideAmounts,
                            size: 34,
                            weight: .bold,
                            color: isOver ? AppTheme.expenseColor : .primary
                        )
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        Button {
                            Haptics.light()
                            if let cur = appState.document.settings.monthlyTotalBudget, cur > 0 {
                                totalBudgetInput = String(format: "%.0f", cur)
                            } else {
                                totalBudgetInput = ""
                            }
                            showTotalBudgetEditor = true
                        } label: {
                            Label(overview.usesCustomTotalBudget ? "调整总预算" : "设月总预算", systemImage: "slider.horizontal.3")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        if let daily = overview.dailyAllowance, let days = overview.daysRemaining {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("余 \(days) 天日均")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                MoneyText(daily, hidden: appState.hideAmounts, size: 17, weight: .bold, color: Color.accentColor)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(isOver ? AppTheme.expenseColor : (overview.ratio >= 0.8 ? AppTheme.warningColor : Color.accentColor))
                            .frame(width: geo.size.width * min(max(overview.ratio, 0), 1))
                            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: overview.ratio)
                    }
                }
                .frame(height: 8)

                HStack {
                    Text("已支出 \(MoneyMath.format(overview.totalSpent, hidden: appState.hideAmounts))")
                    Spacer()
                    if overview.totalBudget > 0 {
                        if overview.usesCustomTotalBudget && overview.categoryBudgetSum > 0 {
                            Text("总预算 \(MoneyMath.format(overview.totalBudget, hidden: appState.hideAmounts)) (\(Int((overview.ratio * 100).rounded()))%) · 分类合计 \(MoneyMath.format(overview.categoryBudgetSum, hidden: appState.hideAmounts))")
                        } else {
                            Text("总预算 \(MoneyMath.format(overview.totalBudget, hidden: appState.hideAmounts)) (\(Int((overview.ratio * 100).rounded()))%)")
                        }
                    } else {
                        Text("点右上角设月总预算，或点下方分类分项设置")
                    }
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
        }
    }

    private func categoryBudgetsCard(overview: BudgetOverview) -> some View {
        LedgerCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("分类预算")
                        .font(.headline)
                    Spacer()
                    Text("轻点可调额")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if overview.items.isEmpty && appState.document.expenseCategories.isEmpty {
                    Text("暂无支出分类")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    let allCategories = appState.document.expenseCategories.map { cat -> CategoryBudgetItem in
                        if let existing = overview.items.first(where: { $0.name == cat.name }) {
                            return existing
                        }
                        let factor = appState.selectedMonth == 0 ? 12.0 : 1.0
                        return CategoryBudgetItem(name: cat.name, spent: 0, budget: MoneyMath.round2(cat.budget * factor))
                    }
                    let extraSpent = overview.items.filter { item in
                        !allCategories.contains(where: { $0.name == item.name })
                    }
                    let displayList = (allCategories + extraSpent).sorted { lhs, rhs in
                        if lhs.ratio != rhs.ratio { return lhs.ratio > rhs.ratio }
                        return lhs.budget > rhs.budget
                    }

                    ForEach(displayList) { item in
                        let vis = CategoryVisuals.resolve(category: item.name, type: .expense, customStyles: appState.document.categoryStyles)
                        Button {
                            Haptics.light()
                            let monthlyVal = appState.document.expenseCategories.first(where: { $0.name == item.name })?.budget ?? 0
                            budgetInput = monthlyVal > 0 ? String(format: "%.0f", monthlyVal) : ""
                            editingCategory = item
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    ZStack {
                                        Circle().fill(vis.color.opacity(0.15)).frame(width: 26, height: 26)
                                        Image(systemName: vis.icon)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(vis.color)
                                    }
                                    Text(item.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if item.budget > 0 {
                                        Text("\(item.percent)% · \(MoneyMath.format(item.spent, hidden: appState.hideAmounts)) / \(MoneyMath.format(item.budget, hidden: appState.hideAmounts))")
                                            .font(.caption.weight(.medium))
                                            .monospacedDigit()
                                            .foregroundStyle(item.isOver ? AppTheme.expenseColor : .secondary)
                                    } else {
                                        Text(item.spent > 0 ? "\(MoneyMath.format(item.spent, hidden: appState.hideAmounts)) · 未设预算" : "未设预算")
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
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
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func expenseRankingCard(ranks: [CategorySlice]) -> some View {
        LedgerCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("支出排行")
                    .font(.headline)

                if ranks.isEmpty {
                    Text("当前周期没有支出记录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    let maxAmt = ranks.first?.amount ?? 1
                    ForEach(Array(ranks.enumerated()), id: \.element.id) { idx, slice in
                        let vis = CategoryVisuals.resolve(category: slice.name, type: .expense, customStyles: appState.document.categoryStyles)
                        Button {
                            Haptics.selection()
                            appState.jumpToLedger(category: slice.name, type: .expense)
                        } label: {
                            HStack(spacing: 10) {
                                Text("\(idx + 1)")
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18)

                                ZStack {
                                    Circle().fill(vis.color.opacity(0.15)).frame(width: 26, height: 26)
                                    Image(systemName: vis.icon)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(vis.color)
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(slice.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Text("\(MoneyMath.format(slice.amount, hidden: appState.hideAmounts)) · \(Int((slice.share * 100).rounded()))%")
                                            .font(.caption.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.primary.opacity(0.07))
                                            Capsule()
                                                .fill(vis.color)
                                                .frame(width: max(8, geo.size.width * (slice.amount / max(1, maxAmt))))
                                        }
                                    }
                                    .frame(height: 5)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func budgetAdjustSheet(for item: CategoryBudgetItem) -> some View {
        NavigationStack {
            Form {
                Section("「\(item.name)」每月预算（元）") {
                    TextField("0 表示不设预算", text: $budgetInput)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                Section("快捷额度") {
                    HStack(spacing: 8) {
                        ForEach([200, 500, 1000, 1500, 2000], id: \.self) { preset in
                            Button("¥\(preset)") {
                                Haptics.selection()
                                budgetInput = "\(preset)"
                            }
                            .buttonStyle(.bordered)
                            .font(.caption.weight(.semibold))
                        }
                    }
                }
            }
            .navigationTitle("调整月预算")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { editingCategory = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let val = Double(budgetInput.trimmingCharacters(in: .whitespaces)) ?? 0
                        appState.updateCategoryBudget(name: item.name, budget: max(0, val))
                        editingCategory = nil
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.height(300)])
    }

    private var totalBudgetAdjustSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("输入每月总预算（元）", text: $totalBudgetInput)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                } header: {
                    Text("独立月度总预算")
                } footer: {
                    Text("设置后直接按总盘子计算每月剩余预算与每日可用额度，无需逐一给每个小分类拆分预算。")
                }

                Section("快捷额度") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach([2000, 3000, 5000, 8000, 10000], id: \.self) { preset in
                                Button("¥\(preset)") {
                                    Haptics.selection()
                                    totalBudgetInput = "\(preset)"
                                }
                                .buttonStyle(.bordered)
                                .font(.caption.weight(.semibold))
                            }
                        }
                    }
                }

                if appState.document.settings.monthlyTotalBudget != nil {
                    Section {
                        Button("恢复按各分类预算自动汇总", role: .destructive) {
                            appState.setMonthlyTotalBudget(nil)
                            showTotalBudgetEditor = false
                        }
                    }
                }
            }
            .navigationTitle("月度总预算")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showTotalBudgetEditor = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let val = Double(totalBudgetInput.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)) ?? 0
                        appState.setMonthlyTotalBudget(val > 0 ? val : nil)
                        showTotalBudgetEditor = false
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.height(380)])
    }
}
