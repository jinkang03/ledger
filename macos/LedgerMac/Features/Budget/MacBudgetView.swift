import SwiftUI

public struct MacBudgetView: View {
    @Environment(MacAppState.self) private var appState
    @State private var editingItem: CategoryBudgetItem?
    @State private var budgetInput = ""
    @State private var showTotalBudgetSheet = false
    @State private var totalBudgetInput = ""

    public init() {}

    public var body: some View {
        let overview = LedgerCalculator.budgetOverview(year: appState.selectedYear, month: appState.selectedMonth, in: appState.document)
        let period = LedgerCalculator.periodSummary(year: appState.selectedYear, month: appState.selectedMonth, in: appState.document)
        let ranks = LedgerCalculator.categoryBreakdown(rows: period.countedTransactions, type: .expense)
        let isOver = overview.remaining < 0 && overview.totalBudget > 0

        ScrollView {
            VStack(spacing: 18) {
                MacCard(padding: 20) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text(appState.selectedMonth == 0 ? "全年剩余可用预算" : "本月剩余可用预算")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    Text(overview.usesCustomTotalBudget ? "独立月度总预算" : "按分类预算汇总")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(overview.usesCustomTotalBudget ? Color.accentColor : .secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(
                                            (overview.usesCustomTotalBudget ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.12)),
                                            in: Capsule()
                                        )
                                }
                                MoneyText(overview.totalBudget > 0 ? overview.remaining : -overview.totalSpent, hidden: appState.hideAmounts, size: 34, weight: .bold, color: isOver ? AppTheme.expenseColor : .primary)
                            }
                            Spacer()

                            HStack(spacing: 12) {
                                Button {
                                    if let cur = appState.document.settings.monthlyTotalBudget, cur > 0 {
                                        totalBudgetInput = String(format: "%.0f", cur)
                                    } else {
                                        totalBudgetInput = ""
                                    }
                                    showTotalBudgetSheet = true
                                } label: {
                                    Label(overview.usesCustomTotalBudget ? "调整总预算" : "设月度总预算", systemImage: "slider.horizontal.3")
                                }
                                .adaptiveSecondaryButtonStyle()

                                if let daily = overview.dailyAllowance, let days = overview.daysRemaining {
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("本月余 \(days) 天 · 日均可用")
                                            .font(.caption).foregroundStyle(.secondary)
                                        MoneyText(daily, hidden: appState.hideAmounts, size: 22, weight: .bold, color: Color.accentColor)
                                    }
                                    .padding(.horizontal, 14).padding(.vertical, 10)
                                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                            }
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(isOver ? AppTheme.expenseColor : (overview.ratio >= 0.8 ? AppTheme.warningColor : Color.accentColor))
                                    .frame(width: geo.size.width * min(max(overview.ratio, 0), 1))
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
                                Text("点击右上角设独立月度总预算，或点下方分类分项设置")
                            }
                        }
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .top, spacing: 18) {
                    // Category Budgets
                    MacCard {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("分类月预算（点击可调额）").font(.headline)
                                Spacer()
                            }

                            let factor = appState.selectedMonth == 0 ? 12.0 : 1.0
                            let allCats = appState.document.expenseCategories.map { cat -> CategoryBudgetItem in
                                if let existing = overview.items.first(where: { $0.name == cat.name }) { return existing }
                                return CategoryBudgetItem(name: cat.name, spent: 0, budget: MoneyMath.round2(cat.budget * factor))
                            }
                            let extra = overview.items.filter { item in !allCats.contains(where: { $0.name == item.name }) }
                            let list = (allCats + extra).sorted { $0.ratio > $1.ratio }

                            ForEach(list) { item in
                                let vis = CategoryVisuals.resolve(category: item.name, type: .expense, customStyles: appState.document.categoryStyles)
                                Button {
                                    let monthly = appState.document.expenseCategories.first(where: { $0.name == item.name })?.budget ?? 0
                                    budgetInput = monthly > 0 ? String(format: "%.0f", monthly) : ""
                                    editingItem = item
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(spacing: 8) {
                                            ZStack {
                                                Circle().fill(vis.color.opacity(0.15)).frame(width: 24, height: 24)
                                                Image(systemName: vis.icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(vis.color)
                                            }
                                            Text(item.name).font(.subheadline.weight(.semibold))
                                            Spacer()
                                            Text(item.budget > 0
                                                 ? "\(item.percent)% · \(MoneyMath.format(item.spent, hidden: appState.hideAmounts)) / \(MoneyMath.format(item.budget, hidden: appState.hideAmounts))"
                                                 : (item.spent > 0 ? "\(MoneyMath.format(item.spent, hidden: appState.hideAmounts)) · 未设预算" : "未设预算"))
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
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Expense Rank
                    MacCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("支出排行（点击查明细）").font(.headline)
                            if ranks.isEmpty {
                                Text("当前周期暂无支出").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
                            } else {
                                let maxVal = ranks.first?.amount ?? 1
                                ForEach(Array(ranks.enumerated()), id: \.element.id) { idx, slice in
                                    let vis = CategoryVisuals.resolve(category: slice.name, type: .expense, customStyles: appState.document.categoryStyles)
                                    Button {
                                        appState.jumpToLedger(category: slice.name, type: .expense)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text("\(idx + 1)").font(.caption.weight(.bold)).monospacedDigit().foregroundStyle(.secondary).frame(width: 18)
                                            ZStack {
                                                Circle().fill(vis.color.opacity(0.15)).frame(width: 24, height: 24)
                                                Image(systemName: vis.icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(vis.color)
                                            }
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack {
                                                    Text(slice.name).font(.subheadline.weight(.medium))
                                                    Spacer()
                                                    Text("\(MoneyMath.format(slice.amount, hidden: appState.hideAmounts)) · \(Int((slice.share * 100).rounded()))%")
                                                        .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                                                }
                                                GeometryReader { geo in
                                                    ZStack(alignment: .leading) {
                                                        Capsule().fill(Color.primary.opacity(0.07))
                                                        Capsule()
                                                            .fill(vis.color)
                                                            .frame(width: max(8, geo.size.width * (slice.amount / max(1, maxVal))))
                                                    }
                                                }
                                                .frame(height: 5)
                                            }
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
            .padding(.bottom, 32)
        }
        .sheet(item: $editingItem) { item in
            VStack(spacing: 16) {
                Text("调整「\(item.name)」每月预算").font(.headline)
                TextField("输入月预算（0 表示不设）", text: $budgetInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                HStack(spacing: 8) {
                    ForEach([200, 500, 1000, 1500, 2000], id: \.self) { v in
                        Button("¥\(v)") { budgetInput = "\(v)" }
                            .adaptiveSecondaryButtonStyle()
                            .controlSize(.small)
                    }
                }
                HStack {
                    Button("取消") { editingItem = nil }
                    Spacer()
                    Button("保存") {
                        appState.updateCategoryBudget(name: item.name, budget: max(0, Double(budgetInput) ?? 0))
                        editingItem = nil
                    }
                    .keyboardShortcut(.return, modifiers: [])
                    .adaptivePrimaryButtonStyle()
                }
            }
            .padding(22)
            .frame(width: 340)
        }
        .sheet(isPresented: $showTotalBudgetSheet) {
            VStack(alignment: .leading, spacing: 16) {
                Text("设置独立月度总预算").font(.headline)
                Text("设置后直接按总盘子计算每月剩余预算与每日可用额度，无需逐一给每个小分类拆分预算。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("输入每月总预算（元）", text: $totalBudgetInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                HStack(spacing: 8) {
                    ForEach([2000, 3000, 5000, 8000, 10000], id: \.self) { v in
                        Button("¥\(v)") { totalBudgetInput = "\(v)" }
                            .adaptiveSecondaryButtonStyle()
                            .controlSize(.small)
                    }
                }
                HStack {
                    if appState.document.settings.monthlyTotalBudget != nil {
                        Button("恢复按分类汇总", role: .destructive) {
                            appState.setMonthlyTotalBudget(nil)
                            showTotalBudgetSheet = false
                        }
                    }
                    Spacer()
                    Button("取消") { showTotalBudgetSheet = false }
                    Button("保存") {
                        let val = Double(totalBudgetInput.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)) ?? 0
                        appState.setMonthlyTotalBudget(val > 0 ? val : nil)
                        showTotalBudgetSheet = false
                    }
                    .keyboardShortcut(.return, modifiers: [])
                    .adaptivePrimaryButtonStyle()
                }
            }
            .padding(22)
            .frame(width: 400)
        }
    }
}
