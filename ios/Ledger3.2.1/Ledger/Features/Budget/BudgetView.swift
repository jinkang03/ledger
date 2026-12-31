import SwiftUI

public struct BudgetView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editingCategory: CategoryBudgetItem?
    @State private var budgetInput: String = ""
    @State private var onlyMonth=true
    @State private var showTotalBudgetEditor = false
    @State private var totalBudgetInput: String = ""
    @State private var showPlanDetails = false

    private var accent: Color { appState.accentColor(for: colorScheme) }

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let years = Array(Set(state.cachedSummary.years + [state.selectedYear])).sorted(by: >)
        let overview = LedgerCalculator.budgetOverview(year: state.selectedYear, month: state.selectedMonth, in: state.document, now: LedgerDate.date(from: state.today) ?? Date(), asOf: state.today)
        let period = LedgerCalculator.periodSummary(year: state.selectedYear, month: state.selectedMonth, in: state.document, asOf: state.today)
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

                        NavigationLink { PlanSettings() } label: {
                            LedgerCard(padding: 14) {
                                HStack {
                                    Label("发薪周期、预算滚存与提醒", systemImage: "calendar.badge.clock")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                        }
                        .buttonStyle(.plain)
                        if state.hideAmounts {
                            LedgerCard {
                                VStack(alignment: .leading, spacing: 12) {
                                    Label("预算金额、进度和排行已隐藏", systemImage: "eye.slash")
                                    Button {
                                        Haptics.selection()
                                        state.hideAmounts = false
                                    } label: {
                                        Text("显示金额")
                                            .font(.subheadline.weight(.semibold))
                                            .frame(minHeight: 30)
                                    }
                                    .buttonStyle(.glass)
                                }
                            }
                        } else {
                        totalBudgetHeroCard(overview: overview)

                        let alertItems = overview.items.filter { $0.budget > 0 && ($0.isOver || $0.isWarning) }
                        if !alertItems.isEmpty {
                            LedgerCard(padding: 14) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("重点关注分类（点按直达明细）")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.secondary)
                                    ForEach(alertItems.prefix(4)) { item in
                                        let diff = MoneyMath.round2(item.budget - item.spent)
                                        Button {
                                            Haptics.selection()
                                            state.jumpToLedger(category: item.name, type: .expense)
                                            state.ledgerFilter.fromBudget = true
                                            state.ledgerFilter.throughDate = state.today
                                        } label: {
                                            HStack {
                                                Text(diff >= 0
                                                     ? "「\(item.name)」已用 \(item.percent)%，还剩 \(MoneyMath.format(diff, hidden: state.hideAmounts))"
                                                     : "「\(item.name)」已超出预算 \(MoneyMath.format(-diff, hidden: state.hideAmounts))")
                                                    .font(.subheadline.weight(.medium))
                                                    .monospacedDigit()
                                                    .foregroundStyle(diff < 0 ? AppTheme.expenseColor : AppTheme.warningColor)
                                                Spacer()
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

                        categoryBudgetsCard(overview: overview)

                        expenseRankingCard(ranks: expenseRanks)

                        if let p = state.planResult {
                            Button {
                                Haptics.light()
                                showPlanDetails = true
                            } label: {
                                LedgerCard(padding: 16) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        let paydayLayout = typeSize >= .xxLarge
                                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                            : AnyLayout(HStackLayout(spacing: 10))
                                        paydayLayout {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text("发薪前可花")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(.secondary)
                                                Text(state.cash(p.available))
                                                    .font(.title3.bold())
                                                    .fontDesign(.rounded)
                                                    .monospacedDigit()
                                                    .foregroundStyle(p.available < 0 ? AppTheme.expenseColor : .primary)
                                            }
                                            if typeSize < .xxLarge { Spacer(minLength: 6) }
                                            HStack(spacing: 4) {
                                                Text("查看预留明细")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(accent)
                                                Image(systemName: "chevron.right")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)

                                        Text("扣除预留后再按阶段上限计算，由参与账户的余额、预留与阶段上限得出。上方预算按所选自然月或全年统计。")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .contentShape(Rectangle())
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 140)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("预算")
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

                    Button {
                        Haptics.light()
                        state.activeSheet = .settings
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
            .sheet(isPresented: $showPlanDetails) {
                if let plan = state.planResult {
                    AvailableBreakdownSheet(plan: plan)
                } else {
                    NavigationStack {
                        ContentUnavailableView("正在计算发薪周期", systemImage: "calendar.badge.clock", description: Text("请稍候或先添加账户。"))
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("完成") { showPlanDetails = false }
                                }
                            }
                    }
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
        let stackedTop = typeSize >= .xLarge
        let topLayout = stackedTop
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))

        return LedgerCard(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                topLayout {
                    VStack(alignment: .leading, spacing: 6) {
                        let titleBadgeLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 6))
                        titleBadgeLayout {
                            Text(appState.selectedMonth == 0 ? "全年剩余可用预算" : "本月剩余可用预算")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                                .minimumScaleFactor(0.85)
                            Text(overview.usesCustomTotalBudget ? "\(scope)总预算" : "按分类汇总")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(overview.usesCustomTotalBudget ? accent : .secondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    (overview.usesCustomTotalBudget ? accent.opacity(0.14) : Color.secondary.opacity(0.12)),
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
                    if !stackedTop { Spacer(minLength: 4) }
                    VStack(alignment: stackedTop ? .leading : .trailing, spacing: 6) {
                        Button {
                            Haptics.light()
                            onlyMonth = true
                            let key = String(format:"%04d-%02d",appState.selectedYear,appState.selectedMonth)
                            if let cur = appState.document.plan.monthly[key] ?? appState.document.settings.monthlyTotalBudget, cur > 0 {
                                totalBudgetInput = String(format: "%.2f", cur)
                            } else {
                                totalBudgetInput = ""
                            }
                            showTotalBudgetEditor = true
                        } label: {
                            Label(overview.usesCustomTotalBudget ? "调整总预算" : "设月总预算", systemImage: "slider.horizontal.3")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 2)
                                .frame(minHeight: 26)
                        }
                        .buttonStyle(.glass)
                        .frame(minHeight: 44)

                        if let daily = overview.dailyAllowance, let days = overview.daysRemaining {
                            VStack(alignment: stackedTop ? .leading : .trailing, spacing: 2) {
                                Text("余 \(days) 天日均")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                MoneyText(daily, hidden: appState.hideAmounts, size: 17, weight: .bold, color: accent)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                    }
                }

                Text(appState.selectedMonth == 0 ? "全年预算 · 今年还能支出多少" : "月度预算 · 本月还能支出多少")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(isOver ? AppTheme.expenseColor : (overview.ratio >= 0.8 ? AppTheme.warningColor : accent))
                            .frame(width: geo.size.width * min(max(overview.ratio, 0), 1))
                            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: overview.ratio)
                    }
                }
                .frame(height: 8)

                let footerLayout = typeSize >= .xxLarge || (overview.usesCustomTotalBudget && overview.categoryBudgetSum > 0)
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                footerLayout {
                    Text(overview.totalSpent < 0
                         ? "\(scope)净退款 \(MoneyMath.format(abs(overview.totalSpent), hidden: appState.hideAmounts))"
                         : "已净支出 \(MoneyMath.format(overview.totalSpent, hidden: appState.hideAmounts))")
                    if typeSize < .xxLarge && !(overview.usesCustomTotalBudget && overview.categoryBudgetSum > 0) {
                        Spacer(minLength: 4)
                    }
                    if overview.totalBudget > 0 {
                        if overview.usesCustomTotalBudget && overview.categoryBudgetSum > 0 {
                            Text("总预算 \(MoneyMath.format(overview.totalBudget, hidden: appState.hideAmounts)) (\(Int((overview.ratio * 100).rounded()))%) · 分类合计 \(MoneyMath.format(overview.categoryBudgetSum, hidden: appState.hideAmounts))")
                        } else {
                            Text("总预算 \(MoneyMath.format(overview.totalBudget, hidden: appState.hideAmounts)) (\(Int((overview.ratio * 100).rounded()))%)")
                        }
                    } else {
                        Text("未设预算 · 点右上角设月总预算或下方分项设置")
                    }
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)

                if overview.rolloverAmount > 0 || overview.totalSpent < 0 {
                    let spentFormula = overview.totalSpent < 0
                        ? "+ \(scope)净退款 \(MoneyMath.format(abs(overview.totalSpent), hidden: appState.hideAmounts))"
                        : "− \(scope)净支出 \(MoneyMath.format(overview.totalSpent, hidden: appState.hideAmounts))"
                    Text("口径：\(scope)基础 \(MoneyMath.format(overview.baseBudget, hidden: appState.hideAmounts)) + 上期滚存 \(MoneyMath.format(overview.rolloverAmount, hidden: appState.hideAmounts)) \(spentFormula)")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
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
                        return CategoryBudgetItem(name: cat.name, spent: 0, budget: 0)
                    }
                    let extraSpent = overview.items.filter { item in
                        !allCategories.contains(where: { $0.name == item.name })
                    }
                    let displayList = (allCategories + extraSpent).sorted { lhs, rhs in
                        let lhsHasBudget = lhs.budget > 0
                        let rhsHasBudget = rhs.budget > 0
                        if lhsHasBudget != rhsHasBudget { return lhsHasBudget }
                        if lhs.ratio != rhs.ratio { return lhs.ratio > rhs.ratio }
                        if lhs.spent != rhs.spent { return lhs.spent > rhs.spent }
                        return lhs.budget > rhs.budget
                    }

                    ForEach(displayList) { item in
                        let vis = CategoryVisuals.resolve(category: item.name, type: .expense, customStyles: appState.document.categoryStyles)
                        let iconColor = vis.displayColor(for: colorScheme)
                        Button {
                            Haptics.light()
                            let monthlyVal = appState.selectedMonth == 0 ? (appState.document.expenseCategories.first(where: { $0.name == item.name })?.budget ?? 0) : item.budget
                            onlyMonth = true
                            budgetInput = monthlyVal > 0 ? String(format: "%.2f", monthlyVal) : ""
                            editingCategory = item
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 6) {
                                    let rowStack = typeSize >= .xxLarge
                                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                        : AnyLayout(HStackLayout(spacing: 8))
                                    rowStack {
                                        HStack(spacing: 8) {
                                            ZStack {
                                                Circle().fill(iconColor.opacity(0.15)).frame(width: 26, height: 26)
                                                Image(systemName: vis.icon)
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(iconColor)
                                            }
                                            Text(item.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.8)
                                        }
                                        if typeSize < .xxLarge { Spacer(minLength: 6) }
                                        if item.budget > 0 {
                                            Text("\(item.percent)% · \(MoneyMath.format(item.spent, hidden: appState.hideAmounts)) / \(MoneyMath.format(item.budget, hidden: appState.hideAmounts))")
                                                .font(.caption.weight(.medium))
                                                .monospacedDigit()
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.72)
                                                .foregroundStyle(item.isOver ? AppTheme.expenseColor : .secondary)
                                        } else {
                                            Text(item.spent > 0 ? "\(MoneyMath.format(item.spent, hidden: appState.hideAmounts)) · 未设预算" : "未设预算")
                                                .font(.caption)
                                                .monospacedDigit()
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.75)
                                                .foregroundStyle(.secondary)
                                        }
                                    }

                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.primary.opacity(0.08))
                                            if item.budget > 0 {
                                                Capsule()
                                                    .fill(item.isOver ? AppTheme.expenseColor : (item.isWarning ? AppTheme.warningColor : iconColor))
                                                    .frame(width: geo.size.width * min(max(item.ratio, 0), 1))
                                            }
                                        }
                                    }
                                    .frame(height: 6)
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
                        let iconColor = vis.displayColor(for: colorScheme)
                        Button {
                            Haptics.selection()
                            appState.jumpToLedger(category: slice.name, type: .expense)
                            appState.ledgerFilter.fromBudget = true
                            appState.ledgerFilter.throughDate = appState.today
                        } label: {
                            HStack(spacing: 10) {
                                Text("\(idx + 1)")
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18)

                                ZStack {
                                    Circle().fill(iconColor.opacity(0.15)).frame(width: 26, height: 26)
                                    Image(systemName: vis.icon)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(iconColor)
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    let rankRow = typeSize >= .xxLarge
                                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                        : AnyLayout(HStackLayout(spacing: 6))
                                    rankRow {
                                        Text(slice.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if typeSize < .xxLarge { Spacer(minLength: 4) }
                                        Text("\(MoneyMath.format(slice.amount, hidden: appState.hideAmounts)) · \(Int((slice.share * 100).rounded()))%")
                                            .font(.caption.weight(.semibold))
                                            .monospacedDigit()
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                            .foregroundStyle(.secondary)
                                    }
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.primary.opacity(0.07))
                                            Capsule()
                                                .fill(iconColor)
                                                .frame(width: max(8, geo.size.width * (slice.amount / max(1, maxAmt))))
                                        }
                                    }
                                    .frame(height: 5)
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
                }
            }
        }
    }

    private func budgetAdjustSheet(for item: CategoryBudgetItem) -> some View {
        NavigationStack {
            Form {
                Section("生效范围") {
                    scopePicker
                }
                Section("「\(item.name)」每月预算（元）") {
                    TextField("0 表示不设预算", text: $budgetInput)
                        .keyboardType(.decimalPad)
                        .font(.title2.bold())
                        .fontDesign(.rounded)
                        .monospacedDigit()
                }
                Section("快捷额度") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach([200, 500, 1000, 1500, 2000], id: \.self) { preset in
                                Button {
                                    Haptics.selection()
                                    budgetInput = "\(preset)"
                                } label: {
                                    Text("¥\(preset)")
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .frame(minHeight: 28)
                                }
                                .buttonStyle(.glass)
                                .frame(minHeight: 44)
                            }
                        }
                    }
                }
                let ymKey = String(format: "%04d-%02d", appState.selectedYear, appState.selectedMonth)
                if appState.selectedMonth > 0 && appState.document.plan.byCategory[ymKey]?[item.name] != nil {
                    Section {
                        Button("清除 \(appState.selectedMonth) 月该分类覆写", role: .destructive) {
                            appState.clearMonthBudgetOverride(category: item.name)
                            editingCategory = nil
                        }
                    }
                }
                Section {
                    Button("查看「\(item.name)」当期明细") {
                        editingCategory = nil
                        appState.jumpToLedger(category: item.name, type: .expense)
                        appState.ledgerFilter.fromBudget = true
                        appState.ledgerFilter.throughDate = appState.today
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: onlyMonth) { _, isOnlyMonth in
                let monthKey = String(format: "%04d-%02d", appState.selectedYear, appState.selectedMonth)
                let defaultVal = appState.document.expenseCategories.first(where: { $0.name == item.name })?.budget ?? 0
                let targetVal = isOnlyMonth && appState.selectedMonth > 0
                    ? (appState.document.plan.byCategory[monthKey]?[item.name] ?? defaultVal)
                    : defaultVal
                budgetInput = targetVal > 0 ? String(format: "%.2f", targetVal) : ""
            }
            .navigationTitle("调整月预算")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { editingCategory = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let cleaned = budgetInput.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
                        let rawVal = Double(cleaned) ?? 0
                        let safeVal = rawVal.isFinite ? MoneyMath.round2(max(0, rawVal)) : 0
                        appState.editBudget(category: item.name, amount: safeVal, onlyMonth: onlyMonth)
                        editingCategory = nil
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium,.large])
    }

    @ViewBuilder private var scopePicker: some View {
        if appState.selectedMonth > 0 {
            Picker("生效范围",selection:$onlyMonth) {
                Text("仅 \(appState.selectedMonth) 月").tag(true)
                Text("默认月预算").tag(false)
            }.pickerStyle(.segmented)
        } else { Text("全年视图调整默认月预算").font(.caption) }
    }

    private var totalBudgetAdjustSheet: some View {
        NavigationStack {
            Form {
                Section("生效范围") {
                    scopePicker
                }
                Section {
                    TextField("输入每月总预算（元）", text: $totalBudgetInput)
                        .keyboardType(.decimalPad)
                        .font(.title2.bold())
                        .fontDesign(.rounded)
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
                                Button {
                                    Haptics.selection()
                                    totalBudgetInput = "\(preset)"
                                } label: {
                                    Text("¥\(preset)")
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .frame(minHeight: 28)
                                }
                                .buttonStyle(.glass)
                                .frame(minHeight: 44)
                            }
                        }
                    }
                }

                let currentMonthKey = String(format: "%04d-%02d", appState.selectedYear, appState.selectedMonth)
                let hasMonthOverride = appState.selectedMonth > 0 && appState.document.plan.monthly[currentMonthKey] != nil
                let hasDefaultTotal = appState.document.settings.monthlyTotalBudget != nil
                if hasMonthOverride || hasDefaultTotal {
                    Section("重置选项") {
                        if hasMonthOverride {
                            Button("清除 \(appState.selectedMonth) 月总预算覆写", role: .destructive) {
                                appState.clearMonthBudgetOverride(category: nil)
                                showTotalBudgetEditor = false
                            }
                        }
                        if hasDefaultTotal {
                            Button("恢复按各分类预算自动汇总", role: .destructive) {
                                appState.setMonthlyTotalBudget(nil)
                                showTotalBudgetEditor = false
                            }
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("月度总预算")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: onlyMonth) { _, isOnlyMonth in
                let monthKey = String(format: "%04d-%02d", appState.selectedYear, appState.selectedMonth)
                let monthVal = appState.selectedMonth > 0 ? appState.document.plan.monthly[monthKey] : nil
                let defaultVal = appState.document.settings.monthlyTotalBudget
                let targetVal = (isOnlyMonth && appState.selectedMonth > 0) ? (monthVal ?? defaultVal) : defaultVal
                if let val = targetVal, val > 0 {
                    totalBudgetInput = String(format: "%.2f", val)
                } else {
                    totalBudgetInput = ""
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showTotalBudgetEditor = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let cleaned = totalBudgetInput.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
                        let rawVal = Double(cleaned) ?? 0
                        let safeVal = rawVal.isFinite ? MoneyMath.round2(max(0, rawVal)) : 0
                        appState.editBudget(category: nil, amount: safeVal, onlyMonth: onlyMonth)
                        showTotalBudgetEditor = false
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium,.large])
    }
}
